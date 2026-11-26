// HSP (HashKey Settlement Platform) adapter.
//
// Track 2 requires: "The Payment Agent takes the receiving agent's payment
// terms and creates a Payment Mandate. After completing the wallet signature,
// it uses HSP's existing Gateway to verify and execute the on-chain payment."
//
// STATUS (27 Nov 2026, verified by the build team): the HSP docs host
// (hsp-hackathon.hashkeymerchant.com/docs) does not resolve, the SDK repo
// (github.com/project-hsp/hsp) is 404, and no usable HSP API surfaced in
// search. The HSP Gateway endpoint therefore cannot be verified from the
// VM. This adapter implements the full mandate flow exactly as specified —
// build the mandate from the on-chain terms, EIP-712-sign it with the
// payer's wallet, submit it to the Gateway — and degrades cleanly:
//
//   * Gateway reachable + accepts the mandate  -> HSP_SETTLED (receipt kept)
//   * Gateway unreachable / 404 / 405 / 5xx    -> HspUnavailable: the caller
//     falls back to direct on-chain settlement via MandateVault, same terms,
//     same caps, same audit trail. The fallback is logged, never silent.
//
// The EIP-712 schema below is the contract this adapter offers the Gateway:
// if the real HSP API differs in field names, only `submitToGateway()` needs
// adapting — the mandate terms and the signature stay the same.
const { ethers } = require("ethers");

class HspUnavailable extends Error {
  constructor(message) {
    super(message);
    this.name = "HspUnavailable";
  }
}

const MANDATE_TYPES = {
  PaymentMandate: [
    { name: "payer", type: "address" },
    { name: "payee", type: "address" },
    { name: "token", type: "address" },
    { name: "amount", type: "uint256" },
    { name: "intervalSeconds", type: "uint256" },
    { name: "paymentsTotal", type: "uint256" },
    { name: "expiresAt", type: "uint64" },
    { name: "nonce", type: "uint256" },
  ],
};

function domain(chainId, vaultAddress) {
  return {
    name: "MandatePay",
    version: "1",
    chainId,
    verifyingContract: vaultAddress,
  };
}

/// Build the off-chain HSP Payment Mandate from on-chain mandate terms.
/// `mandate` is the struct returned by MandateVault.getMandate(); `nonce`
/// is the mandateId (unique per mandate).
function buildMandate(mandate, tokenAddress, nonce) {
  return {
    payer: mandate.payer,
    payee: mandate.payee,
    token: tokenAddress,
    amount: mandate.amount,
    intervalSeconds: mandate.intervalSeconds,
    paymentsTotal: mandate.paymentsTotal,
    expiresAt: mandate.expiresAt,
    nonce: BigInt(nonce),
  };
}

/// EIP-712-sign the mandate with the payer's wallet (the "wallet signature"
/// step of the HSP flow).
async function signMandate(payerWallet, chainId, vaultAddress, mandateObj) {
  return payerWallet.signTypedData(domain(chainId, vaultAddress), MANDATE_TYPES, mandateObj);
}

/// Submit a signed mandate to the HSP Gateway. Throws HspUnavailable when
/// the Gateway cannot be reached or does not accept the call — the caller
/// must then settle on-chain instead. Never throws for a business rejection:
/// a Gateway that answers with a structured rejection returns it as data.
async function submitToGateway(gatewayUrl, mandateObj, signature, termsHash) {
  const url = gatewayUrl.replace(/\/$/, "") + "/v1/mandates";
  let res;
  try {
    res = await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ mandate: serializeMandate(mandateObj), signature, termsHash }),
      signal: AbortSignal.timeout(15000),
    });
  } catch (err) {
    throw new HspUnavailable(`Gateway unreachable at ${url}: ${err.message}`);
  }
  if (res.status === 404 || res.status === 405) {
    throw new HspUnavailable(`Gateway does not expose POST /v1/mandates (HTTP ${res.status})`);
  }
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new HspUnavailable(`Gateway HTTP ${res.status}: ${text.slice(0, 200)}`);
  }
  return res.json();
}

function serializeMandate(m) {
  return {
    payer: m.payer,
    payee: m.payee,
    token: m.token,
    amount: m.amount.toString(),
    intervalSeconds: m.intervalSeconds.toString(),
    paymentsTotal: m.paymentsTotal.toString(),
    expiresAt: m.expiresAt.toString(),
    nonce: m.nonce.toString(),
  };
}

module.exports = {
  HspUnavailable,
  MANDATE_TYPES,
  domain,
  buildMandate,
  signMandate,
  submitToGateway,
};
