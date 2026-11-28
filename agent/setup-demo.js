// Demo setup: mint mpUSDC, fund the vault, create one mandate and one
// session for the executor key. Used for the local-anvil E2E and the
// testnet demo (testnet only — never mainnet).
//
// Usage: node setup-demo.js
// Env: RPC_URL, CHAIN_ID, VAULT_ADDRESS, TOKEN_ADDRESS, PAYER_KEY, EXECUTOR_KEY
// Optional: PAYEE_ADDRESS, AMOUNT (default 25 mpUSDC), INTERVAL_SECONDS (default 60),
//           PAYMENTS (default 4), SESSION_EXPIRY_SECONDS (default 86400).
const { ethers } = require("ethers");
const { config, requireConfig } = require("./config");
const { VAULT_ABI, TOKEN_ABI } = require("./vault");

const MINT_ABI = [
  "function mint(address to, uint256 amount)",
  "function approve(address spender, uint256 amount) returns (bool)",
  "function transfer(address to, uint256 amount) returns (bool)",
];
const VAULT_WRITE_ABI = [
  ...VAULT_ABI,
  "function deposit(uint256 amount)",
  "function createMandate(address payee_, uint256 amount_, uint256 intervalSeconds_, uint256 payments_, uint64 expiresAt_) returns (uint256)",
  "function createSession(address agent, uint256 perPaymentCap, uint256 budgetCap, uint64 expiresAt)",
  "function revokeSession(address agent)",
];

async function main() {
  requireConfig();
  const provider = new ethers.JsonRpcProvider(config.rpcUrl, config.chainId);
  // NonceManager: anvil's pending-nonce query lags briefly behind mining,
  // so sequential sends with plain wallets reuse a stale nonce. The manager
  // fetches the nonce once and increments locally after each send.
  const payer = new ethers.NonceManager(new ethers.Wallet(config.payerKey, provider));
  const executor = new ethers.Wallet(config.executorKey, provider);
  const payerAddress = await payer.getAddress();
  const executorAddress = await executor.getAddress();
  const payee = process.env.PAYEE_ADDRESS || executorAddress; // demo: pay the executor
  const amount = BigInt(process.env.AMOUNT || "25000000"); // 25.000000 mpUSDC
  const intervalSeconds = Number(process.env.INTERVAL_SECONDS || 60);
  const payments = Number(process.env.PAYMENTS || 4);
  const total = amount * BigInt(payments);
  const depositAmount = total * 2n; // keep a free balance buffer in the vault

  const token = new ethers.Contract(config.tokenAddress, [...TOKEN_ABI, ...MINT_ABI], payer);
  const vault = new ethers.Contract(config.vaultAddress, VAULT_WRITE_ABI, payer);

  console.log(`Payer:    ${payerAddress}`);
  console.log(`Executor: ${executorAddress}`);
  console.log(`Payee:    ${payee}`);

  let tx = await token.mint(payerAddress, depositAmount);
  await tx.wait();
  console.log(`Minted ${depositAmount} mpUSDC to payer`);

  tx = await token.approve(config.vaultAddress, depositAmount);
  await tx.wait();
  tx = await vault.deposit(depositAmount);
  await tx.wait();
  console.log(`Deposited ${depositAmount} mpUSDC into vault`);

  // Predict the mandateId with a static call (avoids fragile log parsing).
  const mandateId = Number(await vault.createMandate.staticCall(payee, amount, intervalSeconds, payments, 0));
  tx = await vault.createMandate(payee, amount, intervalSeconds, payments, 0);
  await tx.wait();
  console.log(`Mandate #${mandateId} created: ${amount} x ${payments} every ${intervalSeconds}s`);

  // Idempotency (found 28 Nov 2026): createSession reverts with
  // SessionAlreadyActive while an earlier session is still flagged active,
  // even after its expiresAt passed. Revoke a stale active session first.
  const existing = await vault.getSession(payerAddress, executorAddress);
  if (existing.active) {
    tx = await vault.revokeSession(executorAddress);
    await tx.wait();
    console.log(`Revoked existing active session for executor (stale from earlier run)`);
  }

  const expiry = Math.floor(Date.now() / 1000) + Number(process.env.SESSION_EXPIRY_SECONDS || 86400);
  tx = await vault.createSession(executorAddress, amount, total, expiry);
  await tx.wait();
  console.log(`Session created for executor: perPayment=${amount} budget=${total} expiry=${expiry}`);

  console.log(JSON.stringify({ mandateId, vault: config.vaultAddress, token: config.tokenAddress }, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
