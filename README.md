# iKWH Contracts

Solidity contracts for selling iKWH for USDC on Polygon. A single `iKWH` token is shared by independent `StagedSale` contracts, each with its own funding cap and price range.

## Contracts

- **`iKWH`** — a non-transferable token minted by registered sale contracts. Its owner controls sale registration and the transition to migration.
- **`StagedSale`** — a sale stage that accepts six-decimal USDC, distributes referral rewards and mints iKWH to the buyer.

## Sale mechanics

The token owner must register each sale with a fixed minting allowance before it can sell tokens. `maxTokens()` provides the maximum allowance required by a stage:

```text
floor(cap * 1e18 / startPrice)
```

This is the number of token units minted if the entire cap is purchased at the starting price. A sale address can only be registered once. Unused allowance cannot be used after the stage reaches its cap.

The price in USDC per iKWH is calculated before each purchase:

```text
startPrice + floor((endPrice - startPrice) * totalRaised / cap)
```

The entire purchase uses that price; the next purchase uses the updated price. Setting equal start and end prices produces a fixed-price sale. `quote(usdcAmount)` returns the token amount for a purchase.

To buy, the buyer approves the sale contract to spend USDC and calls `buy(usdcAmount, minTokensOut, referrer)`. The minimum output protects against price changes. The referrer must be a nonzero address different from the buyer. The referrer receives 10% of the payment, rounded down to the smallest USDC unit; the treasury receives the remainder. The full payment counts towards the cap.

A stage ends when it reaches its cap or its admin calls `close()`. Closing is irreversible. There is no time limit, and multiple stages may be active concurrently.

## Token and migration

The token has no global supply cap. Its immutable owner can register sale contracts and assign minting allowances; protect this key, preferably with a multisignature wallet. Token transfers and approvals are disabled.

The owner calls `finalizeSale()` to permanently stop minting, then `openMigration()` to enable migration. Holders can then call `burnForMigration(amount, destination)`. The destination's length is checked, but its format is not validated. Processing `MigrationBurn` events on the destination system is separate and must account for finality and prevent duplicate credits.

## Development

Requires [Bun](https://bun.sh/) and [Foundry](https://getfoundry.sh/).

```sh
bun install
bun run build
bun run test
bun run typecheck
```

Run `bun run test:fuzz` for extended fuzz testing.

## Deployment

1. Copy `.env.example` to `.env` and configure the RPC URL, deployer private key and `OWNER_ADDRESS`. Test on Polygon Amoy first.
2. Deploy the token once with `bun run deploy:token:amoy`.
3. Set the token, USDC and treasury addresses in `stage.json`, along with `capUsdc`, `startPrice` and `endPrice`. Amounts and prices are decimal strings with up to six decimal places. Use a six-decimal test USDC on Amoy.
4. Deploy the stage with `bun run deploy:stage:amoy`. For Polygon mainnet, use `deploy:token:polygon` and `deploy:stage:polygon` instead.

Deployment records are written to `deployments/`, including the deployment block and stage registration data. If the deployer is the token owner, the script registers the stage automatically. Otherwise, the owner must call `registerSale` with the sale address and allowance from the record; purchases cannot succeed until registration. To deploy another stage, update `stage.json` and run the stage deployment again with the same token address.

## Security

The contracts have not undergone an independent audit. Deploying new code does not update contracts already deployed. Do not transfer funds directly to the sale contract: it has no function to recover accidentally sent assets.
