// Demo: cancel a mandate and show the instant refund of unspent escrow.
// Usage: MANDATE_ID=2 node cancel-demo.js
// Env: RPC_URL, CHAIN_ID, VAULT_ADDRESS, TOKEN_ADDRESS, PAYER_KEY, EXECUTOR_KEY
// (same .env as the Payment Agent; keys are read from the environment only)
const { ethers } = require("ethers");
const { config, requireConfig } = require("./config");
const { VAULT_ABI, TOKEN_ABI } = require("./vault");

const CANCEL_ABI = [
  ...VAULT_ABI,
  "function cancelMandate(uint256 mandateId)",
  "function balances(address user) view returns (uint256)",
];

async function main() {
  requireConfig();
  const mandateId = Number(process.env.MANDATE_ID || "2");
  const provider = new ethers.JsonRpcProvider(config.rpcUrl, config.chainId);
  const payer = new ethers.NonceManager(new ethers.Wallet(config.payerKey, provider));
  const payerAddress = await payer.getAddress();
  const vault = new ethers.Contract(config.vaultAddress, CANCEL_ABI, payer);
  const token = new ethers.Contract(config.tokenAddress, TOKEN_ABI, provider);

  const before = await vault.getMandate(mandateId);
  const freeBefore = await vault.balances(payerAddress);
  const vaultBefore = await vault.vaultBalance();
  console.log(`Mandate #${mandateId} before cancel: paymentsLeft=${before.paymentsLeft} active=${before.active}`);
  console.log(`Payer free vault balance before: ${freeBefore} mpUSDC (raw units)`);
  console.log(`Vault total balance before:     ${vaultBefore} mpUSDC (raw units)`);

  const tx = await vault.cancelMandate(mandateId);
  const receipt = await tx.wait();
  console.log(`Mandate #${mandateId} cancelled — tx ${receipt.hash} (block ${receipt.blockNumber})`);

  const after = await vault.getMandate(mandateId);
  const freeAfter = await vault.balances(payerAddress);
  const vaultAfter = await vault.vaultBalance();
  const payeeBal = await token.balanceOf(before.payee);
  console.log(`Mandate #${mandateId} after cancel:  paymentsLeft=${after.paymentsLeft} active=${after.active}`);
  console.log(`Payer free vault balance after:  ${freeAfter} mpUSDC (raw units)`);
  console.log(`Vault total balance after:      ${vaultAfter} mpUSDC (raw units)`);
  console.log(`Refunded to payer free balance: ${freeAfter - freeBefore} mpUSDC (raw units)`);
  console.log(`Payee mpUSDC balance:           ${payeeBal} mpUSDC (raw units)`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
