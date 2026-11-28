// One-off: refresh the executor session after a stale active session
// blocked setup-demo.js (SessionAlreadyActive). Revokes the old session if
// still active, then creates a fresh one. Same .env as the Payment Agent;
// keys are read from the environment only.
// Usage: PER_PAYMENT=25000000 BUDGET=50000000 node refresh-session.js
const { ethers } = require("ethers");
const { config, requireConfig } = require("./config");
const { VAULT_ABI } = require("./vault");

const ABI = [
  ...VAULT_ABI,
  "function createSession(address agent, uint256 perPaymentCap, uint256 budgetCap, uint64 expiresAt)",
  "function revokeSession(address agent)",
];

async function main() {
  requireConfig();
  const provider = new ethers.JsonRpcProvider(config.rpcUrl, config.chainId);
  const payer = new ethers.NonceManager(new ethers.Wallet(config.payerKey, provider));
  const executor = new ethers.Wallet(config.executorKey, provider);
  const payerAddress = await payer.getAddress();
  const executorAddress = await executor.getAddress();
  const vault = new ethers.Contract(config.vaultAddress, ABI, payer);

  const existing = await vault.getSession(payerAddress, executorAddress);
  console.log(`Existing session: active=${existing.active} spent=${existing.spent} expiresAt=${existing.expiresAt}`);
  if (existing.active) {
    const tx = await vault.revokeSession(executorAddress);
    await tx.wait();
    console.log(`Revoked stale active session for executor`);
  }

  const perPayment = BigInt(process.env.PER_PAYMENT || "25000000");
  const budget = BigInt(process.env.BUDGET || "50000000");
  const expiry = Math.floor(Date.now() / 1000) + 86400;
  const tx = await vault.createSession(executorAddress, perPayment, budget, expiry);
  const receipt = await tx.wait();
  console.log(`Session created for executor: perPayment=${perPayment} budget=${budget} expiry=${expiry} — tx ${receipt.hash} (block ${receipt.blockNumber})`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
