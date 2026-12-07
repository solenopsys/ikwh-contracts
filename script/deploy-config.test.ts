import { expect, test } from 'bun:test';
import { parseStageConfig } from './deploy-config';

const config = {
  token: '0x1111111111111111111111111111111111111111',
  usdc: '0x2222222222222222222222222222222222222222',
  treasury: '0x3333333333333333333333333333333333333333',
  capUsdc: '40000', startPrice: '0.025', endPrice: '0.05',
};

test('parses USDC units and calculates the maximum token allowance', () => {
  const stage = parseStageConfig(config);
  expect(stage.cap).toBe(40_000_000_000n);
  expect(stage.startPrice).toBe(25_000n);
  expect(stage.quota).toBe(1_600_000n * 10n ** 18n);
});

test('rejects invalid addresses, amounts and price ranges', () => {
  expect(() => parseStageConfig({ ...config, token: '0x0000000000000000000000000000000000000000' })).toThrow();
  expect(() => parseStageConfig({ ...config, capUsdc: '1.0000001' })).toThrow();
  expect(() => parseStageConfig({ ...config, capUsdc: '0' })).toThrow();
  expect(() => parseStageConfig({ ...config, endPrice: '0.01' })).toThrow();
});
