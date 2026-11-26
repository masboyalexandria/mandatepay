// MandatePay demo UI — talks to MandateVault on HSK testnet (133) or a local anvil.
// Fill in the vault/token addresses after deployment (see deployments.json).
// No keys here: the browser wallet (MetaMask) signs everything.

const VAULT_ABI = [
  "function deposit(uint256 amount)",
  "function withdraw(uint256 amount)",
  "function createMandate(address payee_, uint256 amount_, uint256 intervalSeconds_, uint256 payments_, uint64 expiresAt_) returns (uint256)",
  "function cancelMandate(uint256 mandateId)",
  "function executePayment(uint256 mandateId)",
  "function mandateCount() view returns (uint256)",
  "function getMandate(uint256 mandateId) view returns (tuple(address payer, address payee, uint256 amount, uint256 intervalSeconds, uint256 paymentsLeft, uint256 paymentsTotal, uint256 nextDueAt, uint64 expiresAt, bool active))",
  "function dueMandateIds(uint256 timestamp_, uint256 maxCount_) view returns (uint256[])",
  "function balances(address) view returns (uint256)",
  "event MandateCreated(uint256 indexed mandateId, address indexed payer, address indexed payee, uint256 amount, uint256 intervalSeconds, uint256 payments)",
  "event PaymentExecuted(uint256 indexed mandateId, address indexed executor, address indexed payee, uint256 amount, uint256 paymentsLeft)",
];
const TOKEN_ABI = [
  "function approve(address spender, uint256 amount) returns (bool)",
  "function balanceOf(address) view returns (uint256)",
  "function mint(address to, uint256 amount)",
  "function decimals() view returns (uint8)",
];

let provider, signer, account, vault, token, vaultAddr, tokenAddr;

const $ = (id) => document.getElementById(id);
function log(msg) {
  $("log").textContent += `[${new Date().toISOString().slice(11, 19)}] ${msg}\n`;
}
function toUnits(str) {
  return ethers.parseUnits(String(str), 6); // mpUSDC has 6 decimals
}
function fromUnits(bn) {
  return ethers.formatUnits(bn, 6);
}

$("connectBtn").onclick = async () => {
  try {
    if (!window.ethereum) return log("No injected wallet found (install MetaMask).");
    provider = new ethers.BrowserProvider(window.ethereum);
    await provider.send("eth_requestAccounts", []);
    signer = await provider.getSigner();
    account = await signer.getAddress();
    const net = await provider.getNetwork();
    vaultAddr = $("vaultAddr").value.trim();
    tokenAddr = $("tokenAddr").value.trim();
    if (!ethers.isAddress(vaultAddr) || !ethers.isAddress(tokenAddr)) {
      return log("Enter valid vault + token addresses first.");
    }
    vault = new ethers.Contract(vaultAddr, VAULT_ABI, signer);
    token = new ethers.Contract(tokenAddr, TOKEN_ABI, signer);
    $("connStatus").textContent = `connected: chain ${net.chainId}`;
    $("acctLine").textContent = `account ${account} — vault ${vaultAddr}`;
    for (const id of ["depositBtn", "createBtn", "refreshBtn", "historyBtn"]) $(id).disabled = false;
    log(`Connected as ${account} on chain ${net.chainId}.`);
    await refreshList();
  } catch (e) {
    log("Connect failed: " + (e.shortMessage || e.message));
  }
};

$("depositBtn").onclick = async () => {
  try {
    const amt = toUnits($("depositAmt").value);
    log(`Approving ${$("depositAmt").value} mpUSDC...`);
    await (await token.approve(vaultAddr, amt)).wait();
    log("Depositing...");
    const tx = await vault.deposit(amt);
    await tx.wait();
    log(`Deposited ${$("depositAmt").value} mpUSDC (tx ${tx.hash.slice(0, 18)}...).`);
  } catch (e) {
    log("Deposit failed: " + (e.shortMessage || e.message));
  }
};

$("createBtn").onclick = async () => {
  try {
    const payee = $("payee").value.trim();
    const amount = toUnits($("payAmount").value);
    const interval = Number($("intervalSec").value);
    const payments = Number($("payments").value);
    const expiry = Number($("expiry").value);
    log(`Creating mandate: ${$("payAmount").value} mpUSDC x ${payments} every ${interval}s to ${payee}...`);
    const id = await vault.createMandate.staticCall(payee, amount, interval, payments, expiry);
    const tx = await vault.createMandate(payee, amount, interval, payments, expiry);
    await tx.wait();
    log(`Mandate #${id} created (tx ${tx.hash.slice(0, 18)}...). Full total escrowed.`);
    await refreshList();
  } catch (e) {
    log("Create failed: " + (e.shortMessage || e.message));
  }
};

async function refreshList() {
  try {
    const count = Number(await vault.mandateCount());
    const block = await provider.getBlock("latest");
    const due = new Set((await vault.dueMandateIds(block.timestamp, 100)).map(Number));
    if (count === 0) {
      $("mandateList").innerHTML = "<p class='sub'>No mandates yet.</p>";
      return;
    }
    let html = "<table><tr><th>ID</th><th>Payee</th><th>Amount</th><th>Left</th><th>Next due</th><th>Status</th><th></th></tr>";
    for (let i = 0; i < count; i++) {
      const m = await vault.getMandate(i);
      const dueAt = new Date(Number(m.nextDueAt) * 1000).toISOString().slice(11, 19);
      const status = !m.active
        ? '<span class="pill done">done</span>'
        : due.has(i)
          ? '<span class="pill due">DUE</span>'
          : '<span class="pill">waiting</span>';
      const canAct = m.active && m.payer.toLowerCase() === account.toLowerCase();
      html += `<tr><td>${i}</td><td class="mono">${m.payee.slice(0, 10)}...</td><td>${fromUnits(m.amount)}</td><td>${m.paymentsLeft}/${m.paymentsTotal}</td><td>${dueAt} UTC</td><td>${status}</td><td>${canAct ? `<button data-exec="${i}">Execute due</button> <button data-cancel="${i}" class="danger">Cancel</button>` : ""}</td></tr>`;
    }
    html += "</table>";
    $("mandateList").innerHTML = html;
    document.querySelectorAll("[data-exec]").forEach((b) => (b.onclick = () => execMandate(Number(b.dataset.exec))));
    document.querySelectorAll("[data-cancel]").forEach((b) => (b.onclick = () => cancelMandate(Number(b.dataset.cancel))));
  } catch (e) {
    log("Refresh failed: " + (e.shortMessage || e.message));
  }
}

async function execMandate(id) {
  try {
    log(`Executing mandate #${id}...`);
    const tx = await vault.executePayment(id);
    const r = await tx.wait();
    log(`Mandate #${id} paid (tx ${r.hash.slice(0, 18)}..., block ${r.blockNumber}).`);
    await refreshList();
  } catch (e) {
    log(`Execute #${id} failed: ` + (e.shortMessage || e.message));
  }
}

async function cancelMandate(id) {
  try {
    log(`Cancelling mandate #${id} (refunds unspent escrow)...`);
    const tx = await vault.cancelMandate(id);
    await tx.wait();
    log(`Mandate #${id} cancelled.`);
    await refreshList();
  } catch (e) {
    log(`Cancel #${id} failed: ` + (e.shortMessage || e.message));
  }
}

$("refreshBtn").onclick = refreshList;

$("historyBtn").onclick = async () => {
  try {
    const events = await vault.queryFilter("PaymentExecuted", 0, "latest");
    if (events.length === 0) {
      $("history").innerHTML = "<p class='sub'>No payments yet.</p>";
      return;
    }
    let html = "<table><tr><th>Mandate</th><th>Executor</th><th>Payee</th><th>Amount</th><th>Left</th></tr>";
    for (const ev of events.slice(-20).reverse()) {
      html += `<tr><td>${ev.args.mandateId}</td><td class="mono">${ev.args.executor.slice(0, 10)}...</td><td class="mono">${ev.args.payee.slice(0, 10)}...</td><td>${fromUnits(ev.args.amount)}</td><td>${ev.args.paymentsLeft}</td></tr>`;
    }
    $("history").innerHTML = html + "</table>";
    log(`Loaded ${events.length} payment event(s).`);
  } catch (e) {
    log("History failed: " + (e.shortMessage || e.message));
  }
};
