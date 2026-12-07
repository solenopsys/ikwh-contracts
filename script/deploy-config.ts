import { getAddress, isAddress, parseUnits, type Address } from 'viem';

export type StageConfig = {
  token: Address;
  usdc: Address;
  treasury: Address;
  cap: bigint;
  startPrice: bigint;
  endPrice: bigint;
  quota: bigint;
};

export function parseAddress(value: unknown, name: string): Address {
  if (typeof value !== 'string' || !isAddress(value) || /^0x0{40}$/i.test(value)) {
    throw new Error(`Invalid ${name}`);
  }
  return getAddress(value);
}

function parseAmount(value: unknown, name: string): bigint {
  if (typeof value !== 'string' || !/^\d+(\.\d{1,6})?$/.test(value)) {
    throw new Error(`Invalid ${name}`);
  }
  const amount = parseUnits(value, 6);
  if (amount <= 0n) throw new Error(`${name} must be positive`);
  return amount;
}

export function parseStageConfig(input: unknown): StageConfig {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Invalid stage configuration');
  const config = input as Record<string, unknown>;
  const token = parseAddress(config.token, 'token');
  const usdc = parseAddress(config.usdc, 'usdc');
  const treasury = parseAddress(config.treasury, 'treasury');
  const cap = parseAmount(config.capUsdc, 'capUsdc');
  const startPrice = parseAmount(config.startPrice, 'startPrice');
  const endPrice = parseAmount(config.endPrice, 'endPrice');
  if (endPrice < startPrice) throw new Error('endPrice must be at least startPrice');
  const quota = cap * 10n ** 18n / startPrice;
  if (quota === 0n) throw new Error('Stage token quota must be positive');
  return { token, usdc, treasury, cap, startPrice, endPrice, quota };
}
