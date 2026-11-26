// Minimal MandateVault ABI — only what the Payment Agent needs.
const VAULT_ABI = [
  "function dueMandateIds(uint256 timestamp_, uint256 maxCount_) view returns (uint256[] memory)",
  "function getMandate(uint256 mandateId) view returns (tuple(address payer, address payee, uint256 amount, uint256 intervalSeconds, uint256 paymentsLeft, uint256 paymentsTotal, uint256 nextDueAt, uint64 expiresAt, bool active))",
  "function getSession(address payer, address agent) view returns (tuple(uint256 perPaymentCap, uint256 budgetCap, uint256 spent, uint64 expiresAt, bool active))",
  "function mandateTermsHash(uint256 mandateId) view returns (bytes32)",
  "function vaultBalance() view returns (uint256)",
  "function executePayment(uint256 mandateId)",
  "event PaymentExecuted(uint256 indexed mandateId, address indexed executor, address indexed payee, uint256 amount, uint256 paymentsLeft)",
];

const TOKEN_ABI = [
  "function balanceOf(address account) view returns (uint256)",
  "function decimals() view returns (uint8)",
];

module.exports = { VAULT_ABI, TOKEN_ABI };
