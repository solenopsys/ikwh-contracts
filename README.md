# pKWH

`pKWH` is a transferable Polygon ERC-20 token with controlled issuance and migration. Transfers and approvals follow standard ERC-20 behavior in every phase. The owner registers an issuer with `registerSale(issuer, allowance)`. An issuer can be a service wallet or a contract. The allowance is denominated in the token's 18-decimal units. The owner can revoke an issuer and its remaining allowance with `revokeIssuer`.

The issuer calls `mint(orderId, recipient, amount)` after independently verifying payment. The nonzero bytes32 order ID is recorded permanently and cannot be used again, even by another issuer. The contract does not check payments, compute prices, maintain sale stages, or protect against a compromised authorized issuer issuing within its allowance.

The owner can finalize issuance and subsequently open migration. Holders then burn their own tokens with `burnForMigration`, supplying the destination.

The deployment script creates a standalone contract. Enabling transfers for an existing deployment requires a new token address and, if there are outstanding balances, a plan to carry them over.

Build and test with `bun install`, `forge build`, and `forge test`. Deployment uses `DEPLOYER_PRIVATE_KEY`, `OWNER_ADDRESS`, and `POLYGON_RPC_URL` or `POLYGON_AMOY_RPC_URL`, followed by `bun run deploy:token:polygon` or `bun run deploy:token:amoy`. The existing iKWH deployment is a separate token and is unaffected.
