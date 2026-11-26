// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MandateVault} from "../src/MandateVault.sol";
import {MockUSDC} from "../src/MockUSDC.sol";

/// @title MandateVault tests
/// @notice Mirrors the AgentPayVault 26-test pattern (funding, session rules,
///         caps, expiry, revocation) and adds the SetPay-derived mandate
///         surface: escrow, time-based due execution, duePlanIds, cancel/refund.
///         Amounts use 6 decimals, mirroring mpUSDC on HSK testnet.
contract MandateVaultTest is Test {
    MockUSDC internal token;
    MandateVault internal vault;

    address internal payer = makeAddr("payer");
    address internal agent = makeAddr("agent");
    address internal payee = makeAddr("payee");
    address internal stranger = makeAddr("stranger");

    uint256 internal constant AMOUNT = 25e6; // per payment
    uint256 internal constant INTERVAL = 1 hours;
    uint256 internal constant PAYMENTS = 4;
    uint256 internal constant TOTAL = 100e6; // AMOUNT * PAYMENTS
    uint256 internal constant PER_PAYMENT_CAP = 25e6;
    uint256 internal constant BUDGET_CAP = 100e6;
    uint256 internal constant DEPOSIT_AMOUNT = 500e6;

    uint64 internal expiry;

    function setUp() public {
        token = new MockUSDC();
        vault = new MandateVault(token);
        expiry = uint64(block.timestamp + 1 days);

        token.mint(payer, 10_000e6);
        vm.prank(payer);
        token.approve(address(vault), type(uint256).max);
    }

    // -- helpers ---------------------------------------------------------------

    function _deposit(uint256 amount) internal {
        vm.prank(payer);
        vault.deposit(amount);
    }

    function _createMandate() internal returns (uint256 id) {
        vm.prank(payer);
        id = vault.createMandate(payee, AMOUNT, INTERVAL, PAYMENTS, 0);
    }

    function _createMandateWithExpiry(uint64 expiresAt_) internal returns (uint256 id) {
        vm.prank(payer);
        id = vault.createMandate(payee, AMOUNT, INTERVAL, PAYMENTS, expiresAt_);
    }

    function _createSession() internal {
        vm.prank(payer);
        vault.createSession(agent, PER_PAYMENT_CAP, BUDGET_CAP, expiry);
    }

    function _setupMandate() internal returns (uint256 id) {
        _deposit(DEPOSIT_AMOUNT);
        id = _createMandate();
    }

    function _setupMandateAndSession() internal returns (uint256 id) {
        id = _setupMandate();
        _createSession();
    }

    function _warpToDue() internal {
        vm.warp(block.timestamp + INTERVAL + 1);
    }

    // -- funding ----------------------------------------------------------------

    function test_Deposit_PullsTokensFromPayer() public {
        _deposit(DEPOSIT_AMOUNT);
        assertEq(token.balanceOf(address(vault)), DEPOSIT_AMOUNT);
        assertEq(vault.balances(payer), DEPOSIT_AMOUNT);
        assertEq(vault.vaultBalance(), DEPOSIT_AMOUNT);
    }

    function test_Deposit_RevertsOnZeroAmount() public {
        vm.prank(payer);
        vm.expectRevert(MandateVault.ZeroAmount.selector);
        vault.deposit(0);
    }

    function test_Withdraw_ByUser_Succeeds() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vault.withdraw(200e6);
        assertEq(token.balanceOf(payer), 10_000e6 - DEPOSIT_AMOUNT + 200e6);
        assertEq(vault.balances(payer), 300e6);
    }

    function test_Withdraw_RevertsAboveBalance() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vm.expectRevert(MandateVault.InsufficientBalance.selector);
        vault.withdraw(DEPOSIT_AMOUNT + 1);
    }

    function test_Withdraw_RevertsOnZeroAmount() public {
        vm.prank(payer);
        vm.expectRevert(MandateVault.ZeroAmount.selector);
        vault.withdraw(0);
    }

    // -- mandate creation ---------------------------------------------------------

    function test_CreateMandate_StoresParameters() public {
        _deposit(DEPOSIT_AMOUNT);
        uint256 id = _createMandate();
        MandateVault.Mandate memory m = vault.getMandate(id);
        assertEq(m.payer, payer);
        assertEq(m.payee, payee);
        assertEq(m.amount, AMOUNT);
        assertEq(m.intervalSeconds, INTERVAL);
        assertEq(m.paymentsLeft, PAYMENTS);
        assertEq(m.paymentsTotal, PAYMENTS);
        assertEq(m.nextDueAt, block.timestamp + INTERVAL);
        assertEq(m.expiresAt, 0);
        assertTrue(m.active);
    }

    function test_CreateMandate_EscrowsFullTotal() public {
        _deposit(DEPOSIT_AMOUNT);
        _createMandate();
        assertEq(vault.balances(payer), DEPOSIT_AMOUNT - TOTAL);
        assertEq(token.balanceOf(address(vault)), DEPOSIT_AMOUNT);
    }

    function test_CreateMandate_RevertsOnZeroPayee() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vm.expectRevert(MandateVault.ZeroAddress.selector);
        vault.createMandate(address(0), AMOUNT, INTERVAL, PAYMENTS, 0);
    }

    function test_CreateMandate_RevertsOnZeroAmount() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vm.expectRevert(MandateVault.ZeroAmount.selector);
        vault.createMandate(payee, 0, INTERVAL, PAYMENTS, 0);
    }

    function test_CreateMandate_RevertsOnZeroInterval() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vm.expectRevert(MandateVault.InvalidInterval.selector);
        vault.createMandate(payee, AMOUNT, 0, PAYMENTS, 0);
    }

    function test_CreateMandate_RevertsOnZeroPayments() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vm.expectRevert(MandateVault.InvalidPayments.selector);
        vault.createMandate(payee, AMOUNT, INTERVAL, 0, 0);
    }

    function test_CreateMandate_RevertsOnPastExpiry() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        vm.expectRevert(MandateVault.InvalidExpiry.selector);
        vault.createMandate(payee, AMOUNT, INTERVAL, PAYMENTS, uint64(block.timestamp));
    }

    function test_CreateMandate_RevertsWhenUnderfunded() public {
        _deposit(TOTAL - 1);
        vm.prank(payer);
        vm.expectRevert(MandateVault.InsufficientBalance.selector);
        vault.createMandate(payee, AMOUNT, INTERVAL, PAYMENTS, 0);
    }

    // -- sessions -------------------------------------------------------------------

    function test_CreateSession_StoresParameters() public {
        _createSession();
        MandateVault.Session memory s = vault.getSession(payer, agent);
        assertEq(s.perPaymentCap, PER_PAYMENT_CAP);
        assertEq(s.budgetCap, BUDGET_CAP);
        assertEq(s.spent, 0);
        assertEq(s.expiresAt, expiry);
        assertTrue(s.active);
    }

    function test_CreateSession_RevertsOnZeroCap() public {
        vm.prank(payer);
        vm.expectRevert(MandateVault.InvalidCap.selector);
        vault.createSession(agent, 0, BUDGET_CAP, expiry);
    }

    function test_CreateSession_RevertsWhenPerPaymentCapExceedsBudget() public {
        vm.prank(payer);
        vm.expectRevert(MandateVault.InvalidCap.selector);
        vault.createSession(agent, BUDGET_CAP + 1, BUDGET_CAP, expiry);
    }

    function test_CreateSession_RevertsOnPastExpiry() public {
        vm.prank(payer);
        vm.expectRevert(MandateVault.InvalidExpiry.selector);
        vault.createSession(agent, PER_PAYMENT_CAP, BUDGET_CAP, uint64(block.timestamp));
    }

    function test_CreateSession_RevertsIfAlreadyActive() public {
        _createSession();
        vm.prank(payer);
        vm.expectRevert(MandateVault.SessionAlreadyActive.selector);
        vault.createSession(agent, PER_PAYMENT_CAP, BUDGET_CAP, expiry);
    }

    function test_Revoke_RevertsIfNotActive() public {
        vm.prank(payer);
        vm.expectRevert(MandateVault.SessionNotActive.selector);
        vault.revokeSession(agent);
    }

    function test_CreateSession_AfterRevoke_StartsFresh() public {
        uint256 id = _setupMandateAndSession();
        _warpToDue();
        vm.prank(agent);
        vault.executePayment(id);
        assertEq(vault.getSession(payer, agent).spent, AMOUNT);

        vm.prank(payer);
        vault.revokeSession(agent);
        vm.prank(payer);
        vault.createSession(agent, PER_PAYMENT_CAP, BUDGET_CAP, expiry);
        assertEq(vault.getSession(payer, agent).spent, 0);
        assertTrue(vault.getSession(payer, agent).active);
    }

    // -- execution --------------------------------------------------------------------

    function test_Execute_ByPayer_Succeeds() public {
        uint256 id = _setupMandate();
        _warpToDue();
        vm.prank(payer);
        vault.executePayment(id);
        assertEq(token.balanceOf(payee), AMOUNT);
        assertEq(vault.getMandate(id).paymentsLeft, PAYMENTS - 1);
    }

    function test_Execute_ByAgent_WithinLimits_Succeeds() public {
        uint256 id = _setupMandateAndSession();
        _warpToDue();
        vm.prank(agent);
        vault.executePayment(id);
        assertEq(token.balanceOf(payee), AMOUNT);
        assertEq(vault.getSession(payer, agent).spent, AMOUNT);
    }

    function test_Execute_EmitsPaymentEvent() public {
        uint256 id = _setupMandateAndSession();
        _warpToDue();
        vm.expectEmit(true, true, true, true);
        emit MandateVault.PaymentExecuted(id, agent, payee, AMOUNT, PAYMENTS - 1);
        vm.prank(agent);
        vault.executePayment(id);
    }

    function test_Execute_ExactCaps_Succeeds() public {
        // Budget exactly equals the mandate total: all 4 payments must land.
        uint256 id = _setupMandateAndSession();
        for (uint256 i = 0; i < PAYMENTS; i++) {
            _warpToDue();
            vm.prank(agent);
            vault.executePayment(id);
        }
        assertEq(token.balanceOf(payee), TOTAL);
        assertEq(vault.getSession(payer, agent).spent, TOTAL);
        assertFalse(vault.getMandate(id).active);
    }

    function test_Execute_RevertsBeforeDue() public {
        uint256 id = _setupMandateAndSession();
        vm.prank(agent);
        vm.expectRevert(MandateVault.MandateNotDue.selector);
        vault.executePayment(id);
    }

    function test_Execute_RevertsAbovePerPaymentCap() public {
        // Mandate amount 50e6, session per-payment cap 25e6.
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        uint256 id = vault.createMandate(payee, 50e6, INTERVAL, 2, 0);
        vm.prank(payer);
        vault.createSession(agent, PER_PAYMENT_CAP, BUDGET_CAP, expiry);
        _warpToDue();
        vm.prank(agent);
        vm.expectRevert(MandateVault.PerPaymentCapExceeded.selector);
        vault.executePayment(id);
    }

    function test_Execute_RevertsWhenBudgetWouldBeExceeded() public {
        // Session budget 50e6 < mandate total 100e6: 2 payments land, 3rd reverts.
        _deposit(DEPOSIT_AMOUNT);
        uint256 id = _createMandate();
        vm.prank(payer);
        vault.createSession(agent, PER_PAYMENT_CAP, 50e6, expiry);
        for (uint256 i = 0; i < 2; i++) {
            _warpToDue();
            vm.prank(agent);
            vault.executePayment(id);
        }
        _warpToDue();
        vm.prank(agent);
        vm.expectRevert(MandateVault.BudgetCapExceeded.selector);
        vault.executePayment(id);
    }

    function test_Execute_RevertsAfterSessionExpiry() public {
        uint256 id = _setupMandateAndSession();
        vm.warp(expiry + 1);
        vm.prank(agent);
        vm.expectRevert(MandateVault.SessionExpired.selector);
        vault.executePayment(id);
    }

    function test_Execute_AtExactSessionExpiry_Succeeds() public {
        uint256 id = _setupMandateAndSession();
        vm.warp(expiry);
        vm.prank(agent);
        vault.executePayment(id);
        assertEq(token.balanceOf(payee), AMOUNT);
    }

    function test_Execute_RevertsAfterRevoke() public {
        uint256 id = _setupMandateAndSession();
        vm.prank(payer);
        vault.revokeSession(agent);
        _warpToDue();
        vm.prank(agent);
        vm.expectRevert(MandateVault.SessionNotActive.selector);
        vault.executePayment(id);
    }

    function test_Execute_RevertsForAddressWithoutSession() public {
        uint256 id = _setupMandateAndSession();
        _warpToDue();
        vm.prank(stranger);
        vm.expectRevert(MandateVault.SessionNotActive.selector);
        vault.executePayment(id);
    }

    function test_Execute_RevertsAfterMandateExpiry() public {
        uint256 id = _setupMandate();
        // Re-create with a 2-hour expiry instead: cancel and rebuild.
        vm.prank(payer);
        vault.cancelMandate(id);
        uint256 id2 = _createMandateWithExpiry(uint64(block.timestamp + 2 hours));
        vm.warp(block.timestamp + 3 hours);
        vm.prank(payer);
        vm.expectRevert(MandateVault.MandateExpired.selector);
        vault.executePayment(id2);
    }

    function test_Execute_CompletesMandateAfterLastPayment() public {
        _deposit(DEPOSIT_AMOUNT);
        vm.prank(payer);
        uint256 id = vault.createMandate(payee, AMOUNT, INTERVAL, 1, 0);
        _warpToDue();
        vm.prank(payer);
        vault.executePayment(id);
        assertFalse(vault.getMandate(id).active);
        assertEq(vault.getMandate(id).paymentsLeft, 0);
        vm.prank(payer);
        vm.expectRevert(MandateVault.MandateNotActive.selector);
        vault.executePayment(id);
    }

    function test_Execute_EscrowProtectsPayments() public {
        // Payer withdraws every free token after creating the mandate;
        // the escrowed payments still land in full.
        uint256 id = _setupMandateAndSession();
        vm.prank(payer);
        vault.withdraw(DEPOSIT_AMOUNT - TOTAL);
        assertEq(vault.vaultBalance(), TOTAL);
        for (uint256 i = 0; i < PAYMENTS; i++) {
            _warpToDue();
            vm.prank(agent);
            vault.executePayment(id);
        }
        assertEq(token.balanceOf(payee), TOTAL);
    }

    // -- due listing & cancel -------------------------------------------------------------

    function test_DueMandateIds_ReturnsDueOnly() public {
        _deposit(DEPOSIT_AMOUNT);
        uint256 id1 = _createMandate();
        uint256 id2 = _createMandate();
        // Only id1 is due: warp past its due time, then id2 was created at the
        // same timestamp so it is due too — create a third one after warping.
        _warpToDue();
        uint256 id3 = _createMandate();
        uint256[] memory due = vault.dueMandateIds(block.timestamp, 10);
        assertEq(due.length, 2);
        assertEq(due[0], id1);
        assertEq(due[1], id2);
        // id3 is not due yet.
        for (uint256 i = 0; i < due.length; i++) {
            assertTrue(due[i] != id3);
        }
    }

    function test_DueMandateIds_RespectsMaxCount() public {
        _deposit(DEPOSIT_AMOUNT);
        _createMandate();
        _createMandate();
        _createMandate();
        _warpToDue();
        uint256[] memory due = vault.dueMandateIds(block.timestamp, 2);
        assertEq(due.length, 2);
    }

    function test_DueMandateIds_EmptyWhenNoneDue() public {
        _setupMandate();
        uint256[] memory due = vault.dueMandateIds(block.timestamp, 10);
        assertEq(due.length, 0);
    }

    function test_Cancel_RefundsUnspentEscrow() public {
        uint256 id = _setupMandate();
        vm.prank(payer);
        vault.cancelMandate(id);
        assertEq(vault.balances(payer), DEPOSIT_AMOUNT);
        assertFalse(vault.getMandate(id).active);
    }

    function test_Cancel_RevertsIfNotPayer() public {
        uint256 id = _setupMandate();
        vm.prank(stranger);
        vm.expectRevert(MandateVault.NotPayer.selector);
        vault.cancelMandate(id);
    }

    function test_Cancel_RevertsIfNotActive() public {
        uint256 id = _setupMandate();
        vm.prank(payer);
        vault.cancelMandate(id);
        vm.prank(payer);
        vm.expectRevert(MandateVault.MandateNotActive.selector);
        vault.cancelMandate(id);
    }

    function test_Cancel_AfterPartialPayments_RefundsRemainder() public {
        uint256 id = _setupMandateAndSession();
        _warpToDue();
        vm.prank(agent);
        vault.executePayment(id);
        vm.prank(payer);
        vault.cancelMandate(id);
        // 1 of 4 paid (25e6); 75e6 refunded to the internal balance.
        assertEq(vault.balances(payer), DEPOSIT_AMOUNT - TOTAL + 75e6);
        assertEq(token.balanceOf(payee), AMOUNT);
    }

    // -- views --------------------------------------------------------------------------------

    function test_MandateTermsHash_MatchesExpected() public {
        uint256 id = _setupMandate();
        bytes32 expected = keccak256(
            abi.encode(payer, payee, address(token), AMOUNT, INTERVAL, PAYMENTS, uint64(0))
        );
        assertEq(vault.mandateTermsHash(id), expected);
    }

    function test_ActiveMandateCount() public {
        _setupMandate();
        _setupMandate();
        assertEq(vault.activeMandateCount(), 2);
        assertEq(vault.mandateCount(), 2);
    }

    function test_GetSession_ReturnsPolicy() public {
        _createSession();
        MandateVault.Session memory s = vault.getSession(payer, agent);
        assertEq(s.budgetCap, BUDGET_CAP);
        // Unknown agent: inactive session, zero caps.
        MandateVault.Session memory s2 = vault.getSession(payer, stranger);
        assertFalse(s2.active);
        assertEq(s2.budgetCap, 0);
    }
}
