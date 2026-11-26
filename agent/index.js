// MandatePay Payment Agent — off-chain scheduler (replaces Reactive Cron,
// which does not exist on HSK Chain).
//
// Loop: poll MandateVault.dueMandateIds(now) -> for each due mandate, build
// the HSP Payment Mandate, sign it with the payer's wallet, submit it to
// the HSP Gateway; if the Gateway is unavailable, settle directly on-chain
// via executePayment() with the executor session key.
//
// Usage:
//   node index.js --once    single polling pass (demo / cron)
//   node index.js --watch   poll forever every POLL_SECONDS
//
// Env: see .env.example. Keys are read from the environment only.
const { ethers } = require("ethers");
const { config, requireConfig } = require("./config");
const { VAULT_ABI } = require("./vault");
const { HspUnavailable, buildMandate, signMandate, submitToGateway } = require("./hsp");

function log(level, msg, extra) {
  const line = `[${new Date().toISOString()}] [${level}] ${msg}`;
  console.log(extra ? `${line} ${JSON.stringify(extra)}` : line);
}

async function runOnce(provider, vault, payerWallet, executorWallet) {
  const block = await provider.getBlock("latest");
  const now = block.timestamp;
  const due = await vault.dueMandateIds(now, config.maxDuePerPoll);
  log("INFO", `Poll at ${now}: ${due.length} mandate(s) due`, { due: due.map(String) });

  for (const id of due) {
    const mandateId = Number(id);
    try {
      const mandate = await vault.getMandate(mandateId);
      const termsHash = await vault.mandateTermsHash(mandateId);

      // --- HSP path: build + sign the Payment Mandate -------------------
      const mandateObj = buildMandate(mandate, config.tokenAddress, mandateId);
      const signature = await signMandate(payerWallet, config.chainId, config.vaultAddress, mandateObj);
      log("INFO", `Mandate #${mandateId}: HSP mandate signed`, { termsHash });

      if (config.hspGatewayUrl) {
        try {
          const receipt = await submitToGateway(config.hspGatewayUrl, mandateObj, signature, termsHash);
          log("HSP_SETTLED", `Mandate #${mandateId} settled via HSP Gateway`, { receipt });
          continue;
        } catch (err) {
          if (!(err instanceof HspUnavailable)) throw err;
          log("WARN", `Mandate #${mandateId}: HSP unavailable (${err.message}) — falling back to on-chain settlement`);
        }
      } else {
        log("INFO", `Mandate #${mandateId}: no HSP Gateway configured — on-chain fallback`);
      }

      // --- On-chain fallback: execute via the executor session key -------
      const tx = await vault.connect(executorWallet).executePayment(mandateId);
      const receipt = await tx.wait();
      log("ONCHAIN_FALLBACK", `Mandate #${mandateId} paid on-chain`, {
        txHash: receipt.hash,
        blockNumber: receipt.blockNumber,
        to: mandate.payee,
        amount: mandate.amount.toString(),
      });
    } catch (err) {
      log("ERROR", `Mandate #${mandateId} failed: ${err.shortMessage || err.message}`);
    }
  }
  return due.length;
}

async function main() {
  requireConfig();
  const watch = process.argv.includes("--watch");
  const provider = new ethers.JsonRpcProvider(config.rpcUrl, config.chainId);
  const vault = new ethers.Contract(config.vaultAddress, VAULT_ABI, provider);
  const payerWallet = new ethers.Wallet(config.payerKey, provider);
  // NonceManager: anvil's pending-nonce query lags briefly behind mining,
  // so sequential sends with plain wallets reuse a stale nonce. The manager
  // fetches the nonce once and increments locally after each send.
  const executorWallet = new ethers.NonceManager(new ethers.Wallet(config.executorKey, provider));

  log("INFO", "MandatePay Payment Agent starting", {
    rpc: config.rpcUrl,
    chainId: config.chainId,
    vault: config.vaultAddress,
    payer: payerWallet.address,
    executor: executorWallet.address,
    hspGateway: config.hspGatewayUrl || "(not configured — on-chain fallback)",
  });

  // Sanity: the executor must hold an active session from the payer, or be
  // the payer itself. Checked lazily per mandate (session errors surface in
  // executePayment and are logged, not fatal to the loop).

  if (watch) {
    for (;;) {
      try {
        await runOnce(provider, vault, payerWallet, executorWallet);
      } catch (err) {
        log("ERROR", `Poll failed: ${err.message}`);
      }
      await new Promise((r) => setTimeout(r, config.pollSeconds * 1000));
    }
  } else {
    await runOnce(provider, vault, payerWallet, executorWallet);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
