// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "./IERC20.sol";

/// @title MandateVault — recurring agent-to-agent payment mandates on HSK Chain
/// @notice MandatePay (HSK Chain Horizon Hackathon, Track 2: Agent Payments &
///         A2A Settlement). Not one-off x402-style payments: a payer agent
///         subscribes to a payee agent's service and the vault pays it out
///         on a schedule, under on-chain-enforced limits.
///
///         Two proven patterns, merged and adapted for HSK (no Reactive Cron
///         exists here, so scheduling is time-based and driven off-chain):
///
///         - AgentPayVault (Aevum): a session key may spend only within a
///           per-payment cap, a total budget cap, and an expiry — and the
///           payer can revoke it instantly. The Payment Agent service holds
///           such a key; it can do exactly one thing: execute due payments.
///         - SetPayVault (Reactive/SetPay): a recurring Plan escrows its full
///           total up front, exposes duePlanIds(), and refunds the unspent
///           remainder on cancelPlan(). Tick-based timing is replaced with
///           block.timestamp.
///
///         HSP (HashKey Settlement Platform) is the track's required
///         settlement path: the Payment Agent builds an off-chain HSP Payment
///         Mandate from the same terms, signs it with the payer's wallet, and
///         submits it to the HSP Gateway. When the HSP sandbox is not
///         reachable, the agent falls back to direct on-chain settlement
///         through executePayment() — same terms, same caps, same audit
///         trail. See the agent service (agent/) and README for the exact
///         fallback status.
///
/// @dev    Single-token, multi-payer. Spending state is updated before any
///         external call (checks-effects-interactions). The vault never holds
///         native HSK; all value is the ERC-20 token.
contract MandateVault {
    // -------------------------------------------------------------------------
    // Types
    // -------------------------------------------------------------------------

    /// @notice A session key's spending policy and cumulative spend,
    ///         granted by one payer to one executor (the Payment Agent key).
    struct Session {
        uint256 perPaymentCap; // max amount allowed for a single payment
        uint256 budgetCap; // max cumulative amount over the session's lifetime
        uint256 spent; // cumulative amount already paid out by this session
        uint64 expiresAt; // last timestamp at which the key may pay
        bool active; // false once revoked (or before creation)
    }

    /// @notice One recurring payment mandate (a subscription from one
    ///         agent to another).
    struct Mandate {
        address payer; // agent/human funding the mandate
        address payee; // receiving agent — paid on every execution
        uint256 amount; // amount paid per payment (token units)
        uint256 intervalSeconds; // seconds between consecutive payments
        uint256 paymentsLeft; // payments still to be executed
        uint256 paymentsTotal; // payments promised at creation
        uint256 nextDueAt; // timestamp at which the next payment falls due
        uint64 expiresAt; // mandate expiry (0 = no expiry beyond payments)
        bool active;
    }

    // -------------------------------------------------------------------------
    // State
    // -------------------------------------------------------------------------

    /// @notice The ERC-20 token this vault holds and pays out (mpUSDC on
    ///         HSK testnet; the HSP stablecoin on mainnet, if any).
    IERC20 public immutable token;

    /// @notice Total number of mandates ever created. IDs are sequential from 0.
    uint256 public mandateCount;

    /// @notice All mandates by ID.
    mapping(uint256 => Mandate) public mandates;

    /// @notice Spendable internal balances (deposits minus escrowed totals).
    mapping(address => uint256) public balances;

    /// @notice Session keys: payer => executor agent key => policy.
    mapping(address payer => mapping(address agent => Session)) private _sessions;

    // -------------------------------------------------------------------------
    // Events
    // -------------------------------------------------------------------------

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event MandateCreated(
        uint256 indexed mandateId,
        address indexed payer,
        address indexed payee,
        uint256 amount,
        uint256 intervalSeconds,
        uint256 payments
    );
    event MandateCancelled(uint256 indexed mandateId, uint256 refunded);
    event SessionCreated(
        address indexed payer, address indexed agent, uint256 perPaymentCap, uint256 budgetCap, uint64 expiresAt
    );
    event SessionRevoked(address indexed payer, address indexed agent);
    event PaymentExecuted(
        uint256 indexed mandateId,
        address indexed executor,
        address indexed payee,
        uint256 amount,
        uint256 paymentsLeft
    );

    // -------------------------------------------------------------------------
    // Errors
    // -------------------------------------------------------------------------

    error ZeroAddress();
    error ZeroAmount();
    error InvalidCap();
    error InvalidExpiry();
    error InvalidInterval();
    error InvalidPayments();
    error InsufficientBalance();
    error InsufficientVaultBalance();
    error SessionAlreadyActive();
    error SessionNotActive();
    error SessionExpired();
    error PerPaymentCapExceeded();
    error BudgetCapExceeded();
    error MandateNotActive();
    error MandateNotDue();
    error MandateExpired();
    error NotPayer();
    error NotAuthorized();
    error TransferFailed();

    // -------------------------------------------------------------------------
    // Constructor
    // -------------------------------------------------------------------------

    /// @param token_ The ERC-20 token the vault will hold and pay out.
    constructor(IERC20 token_) {
        if (address(token_) == address(0)) revert ZeroAddress();
        token = token_;
    }

    // -------------------------------------------------------------------------
    // Funding (any payer)
    // -------------------------------------------------------------------------

    /// @notice Deposit tokens into your internal balance. You must have
    ///         approved this contract for at least `amount` first.
    function deposit(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        _safeTransferFrom(msg.sender, address(this), amount);
        balances[msg.sender] += amount;
        emit Deposited(msg.sender, amount);
    }

    /// @notice Withdraw from your internal (non-escrowed) balance.
    function withdraw(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        if (balances[msg.sender] < amount) revert InsufficientBalance();
        balances[msg.sender] -= amount;
        _safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount);
    }

    // -------------------------------------------------------------------------
    // Mandates
    // -------------------------------------------------------------------------

    /// @notice Create a recurring payment mandate. The full total
    ///         (`amount_ * payments_`) is escrowed from your internal
    ///         balance at creation time, so every promised payment is
    ///         pre-funded and cannot bounce for lack of funds.
    /// @param payee_ Receiving agent of every payment.
    /// @param amount_ Amount paid per payment (token units).
    /// @param intervalSeconds_ Seconds between payments.
    /// @param payments_ Number of payments to execute in total.
    /// @param expiresAt_ Mandate expiry (0 = no expiry beyond payments).
    /// @return mandateId The ID of the new mandate.
    function createMandate(address payee_, uint256 amount_, uint256 intervalSeconds_, uint256 payments_, uint64 expiresAt_)
        external
        returns (uint256 mandateId)
    {
        if (payee_ == address(0)) revert ZeroAddress();
        if (amount_ == 0) revert ZeroAmount();
        if (intervalSeconds_ == 0) revert InvalidInterval();
        if (payments_ == 0) revert InvalidPayments();
        if (expiresAt_ != 0 && expiresAt_ <= block.timestamp) revert InvalidExpiry();

        uint256 total = amount_ * payments_;
        if (balances[msg.sender] < total) revert InsufficientBalance();
        balances[msg.sender] -= total;

        mandateId = mandateCount++;
        mandates[mandateId] = Mandate({
            payer: msg.sender,
            payee: payee_,
            amount: amount_,
            intervalSeconds: intervalSeconds_,
            paymentsLeft: payments_,
            paymentsTotal: payments_,
            nextDueAt: block.timestamp + intervalSeconds_,
            expiresAt: expiresAt_,
            active: true
        });

        emit MandateCreated(mandateId, msg.sender, payee_, amount_, intervalSeconds_, payments_);
    }

    /// @notice Cancel one of your active mandates and refund the unspent
    ///         escrow to your internal balance.
    function cancelMandate(uint256 mandateId) external {
        Mandate storage mandate = mandates[mandateId];
        if (!mandate.active) revert MandateNotActive();
        if (mandate.payer != msg.sender) revert NotPayer();

        uint256 refund = mandate.amount * mandate.paymentsLeft;
        mandate.active = false;
        mandate.paymentsLeft = 0;
        balances[msg.sender] += refund;

        emit MandateCancelled(mandateId, refund);
    }

    // -------------------------------------------------------------------------
    // Sessions (AgentPay pattern): who may execute payments for a payer
    // -------------------------------------------------------------------------

    /// @notice Authorize `agent` (the Payment Agent service key) to execute
    ///         payments on your mandates, within the given caps and lifetime.
    /// @dev Reverts if the agent already has an active session: revoke it
    ///      first, so a `spent` counter can never be silently reset.
    function createSession(address agent, uint256 perPaymentCap, uint256 budgetCap, uint64 expiresAt) external {
        if (agent == address(0)) revert ZeroAddress();
        if (perPaymentCap == 0 || budgetCap == 0 || perPaymentCap > budgetCap) revert InvalidCap();
        if (expiresAt <= block.timestamp) revert InvalidExpiry();
        if (_sessions[msg.sender][agent].active) revert SessionAlreadyActive();

        _sessions[msg.sender][agent] = Session({
            perPaymentCap: perPaymentCap,
            budgetCap: budgetCap,
            spent: 0,
            expiresAt: expiresAt,
            active: true
        });

        emit SessionCreated(msg.sender, agent, perPaymentCap, budgetCap, expiresAt);
    }

    /// @notice Revoke an executor's session key, effective immediately.
    ///         The recorded `spent` is kept for auditability.
    function revokeSession(address agent) external {
        if (!_sessions[msg.sender][agent].active) revert SessionNotActive();
        _sessions[msg.sender][agent].active = false;
        emit SessionRevoked(msg.sender, agent);
    }

    // -------------------------------------------------------------------------
    // Execution — called by the Payment Agent (or the payer directly)
    // -------------------------------------------------------------------------

    /// @notice Execute one due payment of `mandateId`.
    /// @dev The caller must be the mandate's payer, or an executor holding
    ///      an active, unexpired session from that payer with enough cap
    ///      headroom. Every policy check runs on every payment.
    function executePayment(uint256 mandateId) external {
        Mandate storage mandate = mandates[mandateId];

        if (!mandate.active) revert MandateNotActive();
        if (mandate.paymentsLeft == 0) revert MandateNotActive();
        if (block.timestamp < mandate.nextDueAt) revert MandateNotDue();
        if (mandate.expiresAt != 0 && block.timestamp > mandate.expiresAt) revert MandateExpired();

        // --- Authorization ---------------------------------------------------
        if (msg.sender != mandate.payer) {
            Session storage session = _sessions[mandate.payer][msg.sender];
            if (!session.active) revert SessionNotActive();
            if (block.timestamp > session.expiresAt) revert SessionExpired();
            if (mandate.amount > session.perPaymentCap) revert PerPaymentCapExceeded();
            if (session.spent + mandate.amount > session.budgetCap) revert BudgetCapExceeded();
            session.spent += mandate.amount;
        }

        if (mandate.amount > token.balanceOf(address(this))) revert InsufficientVaultBalance();

        // --- Effects (before any external call) ------------------------------
        mandate.paymentsLeft--;
        mandate.nextDueAt = block.timestamp + mandate.intervalSeconds;
        if (mandate.paymentsLeft == 0) {
            mandate.active = false;
        }

        // --- Interaction -------------------------------------------------------
        _safeTransfer(mandate.payee, mandate.amount);

        emit PaymentExecuted(mandateId, msg.sender, mandate.payee, mandate.amount, mandate.paymentsLeft);
    }

    // -------------------------------------------------------------------------
    // Views
    // -------------------------------------------------------------------------

    /// @notice Full mandate terms, for the UI and the HSP mandate builder.
    function getMandate(uint256 mandateId) external view returns (Mandate memory) {
        return mandates[mandateId];
    }

    /// @notice A payer's session policy for one executor key.
    function getSession(address payer, address agent) external view returns (Session memory) {
        return _sessions[payer][agent];
    }

    /// @notice Number of currently active mandates.
    function activeMandateCount() external view returns (uint256 count) {
        for (uint256 i = 0; i < mandateCount; i++) {
            if (mandates[i].active) count++;
        }
    }

    /// @notice IDs of mandates whose next payment is due at or before
    ///         `timestamp_`, capped at `maxCount_` entries. Polled by the
    ///         off-chain Payment Agent scheduler.
    function dueMandateIds(uint256 timestamp_, uint256 maxCount_) external view returns (uint256[] memory due) {
        uint256 found = 0;
        for (uint256 i = 0; i < mandateCount && found < maxCount_; i++) {
            Mandate storage m = mandates[i];
            if (m.active && m.paymentsLeft > 0 && m.nextDueAt <= timestamp_) {
                found++;
            }
        }

        due = new uint256[](found);
        uint256 idx = 0;
        for (uint256 i = 0; i < mandateCount && idx < found; i++) {
            Mandate storage m = mandates[i];
            if (m.active && m.paymentsLeft > 0 && m.nextDueAt <= timestamp_) {
                due[idx++] = i;
            }
        }
    }

    /// @notice keccak256 of a mandate's terms — the off-chain HSP Payment
    ///         Mandate carries the same fields; the Payment Agent cross-checks
    ///         this digest before submitting to the HSP Gateway so the signed
    ///         terms can never drift from the on-chain mandate.
    function mandateTermsHash(uint256 mandateId) external view returns (bytes32) {
        Mandate storage m = mandates[mandateId];
        return keccak256(
            abi.encode(m.payer, m.payee, address(token), m.amount, m.intervalSeconds, m.paymentsTotal, m.expiresAt)
        );
    }

    /// @notice The token balance currently held by the vault.
    function vaultBalance() external view returns (uint256) {
        return token.balanceOf(address(this));
    }

    // -------------------------------------------------------------------------
    // Internal: safe ERC-20 transfers
    // -------------------------------------------------------------------------

    /// @dev Transfer via low-level call; accepts tokens that return `true` and
    ///      tokens that return nothing (legacy style), rejects everything else.
    function _safeTransfer(address to, uint256 amount) internal {
        (bool ok, bytes memory data) =
            address(token).call(abi.encodeWithSelector(IERC20.transfer.selector, to, amount));
        if (!ok || (data.length != 0 && !abi.decode(data, (bool)))) revert TransferFailed();
    }

    /// @dev `transferFrom` counterpart of `_safeTransfer`.
    function _safeTransferFrom(address from, address to, uint256 amount) internal {
        (bool ok, bytes memory data) =
            address(token).call(abi.encodeWithSelector(IERC20.transferFrom.selector, from, to, amount));
        if (!ok || (data.length != 0 && !abi.decode(data, (bool)))) revert TransferFailed();
    }
}
