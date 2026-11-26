// MandatePay Payment Agent — configuration (env-based, no secrets committed).
// Copy .env.example to .env and fill it in. NEVER commit a real .env.
require("dotenv").config();

const config = {
  rpcUrl: process.env.RPC_URL || "https://testnet.hsk.xyz",
  chainId: Number(process.env.CHAIN_ID || 133),
  vaultAddress: process.env.VAULT_ADDRESS || "",
  tokenAddress: process.env.TOKEN_ADDRESS || "",
  // Key that signs the off-chain HSP Payment Mandate (the payer's wallet).
  payerKey: process.env.PAYER_KEY || "",
  // Key that executes due payments on-chain (the Payment Agent session key).
  // In the demo this may be the same agent operational key as the payer.
  executorKey: process.env.EXECUTOR_KEY || "",
  // HSP Gateway base URL. Empty = gateway disabled, on-chain fallback only.
  // The documented HSP docs host (hsp-hackathon.hashkeymerchant.com/docs)
  // did not resolve during the hackathon, and the SDK repo is 404, so the
  // gateway is OFF by default until the HashFans manual is verified.
  hspGatewayUrl: process.env.HSP_GATEWAY_URL || "",
  pollSeconds: Number(process.env.POLL_SECONDS || 10),
  maxDuePerPoll: Number(process.env.MAX_DUE_PER_POLL || 10),
};

function requireConfig() {
  const missing = [];
  if (!config.vaultAddress) missing.push("VAULT_ADDRESS");
  if (!config.tokenAddress) missing.push("TOKEN_ADDRESS");
  if (!config.payerKey) missing.push("PAYER_KEY");
  if (!config.executorKey) missing.push("EXECUTOR_KEY");
  if (missing.length > 0) {
    throw new Error(`Missing required env: ${missing.join(", ")} (see .env.example)`);
  }
}

module.exports = { config, requireConfig };
