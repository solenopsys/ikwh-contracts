import { mkdir } from 'node:fs/promises';
import {
  createPublicClient, createWalletClient, encodeFunctionData, http, parseAbi,
  type Address, type Hex,
} from 'viem';
import { polygon, polygonAmoy } from 'viem/chains';
import { privateKeyToAccount } from 'viem/accounts';
import { parseAddress, parseStageConfig, type StageConfig } from './deploy-config';

const tokenAbi = parseAbi([
  'constructor(address owner_)',
  'function owner() view returns (address)',
  'function phase() view returns (uint8)',
  'function registerSale(address sale, uint256 allowance)',
]);
const saleAbi = parseAbi([
  'constructor(address usdc_, address token_, address treasury_, address admin_, uint256 cap_, uint256 startPrice_, uint256 endPrice_)',
]);
const deploymentsDir = new URL('../deployments/', import.meta.url);

type ContractName = 'iKWH' | 'StagedSale';
type Deployment = { address: Address; hash: Hex; blockNumber: bigint };

function options() {
  const [network, action] = Bun.argv.slice(2);
  if ((network !== 'polygon' && network !== 'amoy') || (action !== 'token' && action !== 'stage')) {
    throw new Error('Usage: bun script/deploy.ts <amoy|polygon> <token|stage>');
  }
  const privateKey = Bun.env.DEPLOYER_PRIVATE_KEY;
  if (!privateKey || !/^0x[0-9a-fA-F]{64}$/.test(privateKey)) throw new Error('Invalid DEPLOYER_PRIVATE_KEY');
  const rpc = network === 'polygon' ? Bun.env.POLYGON_RPC_URL : Bun.env.POLYGON_AMOY_RPC_URL;
  if (!rpc) throw new Error('RPC URL required');
  return {
    action,
    chain: network === 'polygon' ? polygon : polygonAmoy,
    account: privateKeyToAccount(privateKey as Hex),
    rpc,
    owner: parseAddress(Bun.env.OWNER_ADDRESS, 'OWNER_ADDRESS'),
  };
}

async function bytecode(name: ContractName): Promise<Hex> {
  const artifact = await Bun.file(new URL(`../out/${name}.sol/${name}.json`, import.meta.url)).json() as { bytecode: { object: string } };
  const value = artifact.bytecode.object.replace(/^0x/, '');
  if (!value || !/^[0-9a-fA-F]+$/.test(value)) throw new Error(`Invalid ${name} bytecode`);
  return `0x${value}`;
}

async function saveRecord(chainId: number, kind: 'token' | 'stage', address: Address, record: object) {
  await mkdir(deploymentsDir, { recursive: true });
  await Bun.write(new URL(`${chainId}-${kind}-${address}.json`, deploymentsDir), JSON.stringify(record, null, 2));
  console.log(JSON.stringify(record, null, 2));
}

async function main() {
  const { action, chain, account, rpc, owner } = options();
  const client = createPublicClient({ chain, transport: http(rpc) });
  const wallet = createWalletClient({ account, chain, transport: http(rpc) });
  if (await client.getChainId() !== chain.id) throw new Error('Incorrect chain ID');

  async function waitForDeployment(name: ContractName, hash: Hex): Promise<Deployment> {
    const receipt = await client.waitForTransactionReceipt({ hash });
    if (receipt.status !== 'success' || !receipt.contractAddress) throw new Error(`Deploy failed: ${hash}`);
    console.log(`${name}: ${receipt.contractAddress} (tx ${hash})`);
    return { address: receipt.contractAddress, hash, blockNumber: receipt.blockNumber };
  }

  async function deployToken() {
    const hash = await wallet.deployContract({ abi: tokenAbi, bytecode: await bytecode('iKWH'), args: [owner] });
    const result = await waitForDeployment('iKWH', hash);
    await saveRecord(chain.id, 'token', result.address, {
      chainId: chain.id, token: result.address, owner, blockNumber: result.blockNumber.toString(), tx: result.hash,
    });
  }

  async function validateToken(stage: StageConfig) {
    const tokenOwner = await client.readContract({ address: stage.token, abi: tokenAbi, functionName: 'owner' });
    if (tokenOwner.toLowerCase() !== owner.toLowerCase()) throw new Error('OWNER_ADDRESS does not match token owner');
    const phase = await client.readContract({ address: stage.token, abi: tokenAbi, functionName: 'phase' });
    if (phase !== 0) throw new Error('Token sale has been finalized');
  }

  async function deployStage() {
    const file = Bun.env.STAGE_FILE ?? new URL('../stage.json', import.meta.url);
    const stage = parseStageConfig(await Bun.file(file).json());
    await validateToken(stage);
    const { token, usdc, treasury, cap, startPrice, endPrice, quota } = stage;
    const hash = await wallet.deployContract({
      abi: saleAbi, bytecode: await bytecode('StagedSale'),
      args: [usdc, token, treasury, owner, cap, startPrice, endPrice],
    });
    const result = await waitForDeployment('StagedSale', hash);
    const registrationCalldata = encodeFunctionData({ abi: tokenAbi, functionName: 'registerSale', args: [result.address, quota] });
    await saveRecord(chain.id, 'stage', result.address, {
      chainId: chain.id, token, sale: result.address, owner, usdc, treasury,
      cap: cap.toString(), startPrice: startPrice.toString(), endPrice: endPrice.toString(),
      quota: quota.toString(), blockNumber: result.blockNumber.toString(), tx: result.hash, registrationCalldata,
    });
    if (account.address.toLowerCase() !== owner.toLowerCase()) {
      console.log(`Sale is not live. Token owner must call registerSale(${result.address}, ${quota}) on ${token}; calldata is in the deployment record.`);
      return;
    }
    const registrationHash = await wallet.writeContract({ address: token, abi: tokenAbi, functionName: 'registerSale', args: [result.address, quota] });
    const receipt = await client.waitForTransactionReceipt({ hash: registrationHash });
    if (receipt.status !== 'success') throw new Error(`Registration failed: ${registrationHash}`);
    console.log(`Registered; sale is live. Transaction: ${registrationHash}`);
  }

  if (action === 'token') await deployToken();
  else await deployStage();
}

await main();
