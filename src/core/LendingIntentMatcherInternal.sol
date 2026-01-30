// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {LendingStorageLib} from "../storage/LendingStorage.sol";
import {
    LendIntent,
    BorrowIntent,
    Market,
    Loan
} from "../interfaces/ILendingTypes.sol";
import {IPriceOracle} from "../interfaces/IPriceOracle.sol";

import {ErrorsLib} from "../libraries/ErrorsLib.sol";
import {IntentLib} from "../libraries/IntentLib.sol";
import {MathLib} from "../libraries/MathLib.sol";
import {ValidationLib} from "../libraries/ValidationLib.sol";
import {MatchValidationLib} from "../libraries/MatchValidationLib.sol";
import "../libraries/ConstantsLib.sol";

/// @title LendingIntentMatcherInternal
/// @notice Internal implementation functions for LendingIntentMatcherUpgradeable
/// @dev Contains all internal functions separated for cleaner code organization
/// @dev This abstract contract has NO storage of its own - all storage access goes through ERC-7201 namespaced storage
abstract contract LendingIntentMatcherInternal {
    using LendingStorageLib for LendingStorageLib.LendingStorage;

    /// @notice Returns the EIP-712 domain separator
    /// @dev Must be implemented by the inheriting contract
    function domainSeparator() public view virtual returns (bytes32);

    // ============ Internal Functions ============

    function _isHealthy(uint256 loanId) internal view returns (bool) {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        Loan memory loan = $.loans[loanId];

        if (loan.repaid) return true;

        uint256 price = IPriceOracle($.priceOracle).getPrice(loan.collateralToken, loan.loanToken);
        if (price == 0) return false;

        uint256 collateralValue = (loan.collateralAmount * price) / ORACLE_PRICE_SCALE;
        if (collateralValue == 0) return false;

        // Include accrued interest in LTV calculation (inline for memory param)
        (uint256 accruedInterest,) = _accruedInterest(loan);
        uint256 totalDebt = loan.principal + accruedInterest;
        uint256 ltvBpsCurrent = (totalDebt * BASIS_POINTS) / collateralValue;

        bool isOverdue = block.timestamp > loan.startTime + loan.duration;
        bool isUndercollateralized = ltvBpsCurrent >= loan.liquidationLtvBps;

        return !isOverdue && !isUndercollateralized;
    }

    function _accruedInterest(Loan memory loan) internal view returns (uint256 interest, uint256 timeElapsed) {
        if (loan.repaid) return (0, 0);
        timeElapsed = block.timestamp - loan.startTime;
        interest = (loan.principal * loan.interestRateBps * timeElapsed) / (BASIS_POINTS * 365 days);
    }

    function _getValidatedPrice(address priceOracle_, address collateralToken, address loanToken)
        internal
        view
        returns (uint256 price)
    {
        price = IPriceOracle(priceOracle_).getPrice(collateralToken, loanToken);
        if (price == 0) revert ErrorsLib.InvalidPrice();
    }

    function _canMatchLoanIntents(LendIntent calldata lender, BorrowIntent calldata borrower, bytes32 marketId)
        internal
        view
        returns (bool)
    {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        Market storage market = $.markets[marketId];

        // Use shared library for core compatibility checks
        // This ensures view and execution paths have identical validation
        if (!MatchValidationLib.canMatch(lender, borrower, marketId, market, block.timestamp, $.minLtvGapBps)) {
            return false;
        }

        // Additional view-specific validation (not in library due to storage/external calls)
        _validateBorrowerIntent(
            borrower,
            IntentLib.hashBorrower(borrower, domainSeparator(), BORROWER_INTENT_TYPEHASH, CONDITION_TYPEHASH, HOOK_TYPEHASH)
        );
        _validateLenderIntent(
            lender, IntentLib.hashLender(lender, domainSeparator(), LENDER_INTENT_TYPEHASH, CONDITION_TYPEHASH, HOOK_TYPEHASH)
        );

        // Price validation (external oracle call)
        uint256 price = _getValidatedPrice($.priceOracle, market.collateralToken, market.loanToken);
        if (price == 0) return false;

        // Fill amount calculation and collateral sufficiency
        uint256 lenderAvailable = lender.amount - lender.filledAmount;
        uint256 loanLtvBps = borrower.minLtvBps;
        uint256 fillAmount = MathLib.getFillAmount(
            lenderAvailable,
            lender.minFillAmount,
            borrower.borrowAmount,
            borrower.minFillAmount,
            lender.allowPartialFill,
            borrower.allowPartialFill
        );
        if (fillAmount == 0) return false;

        uint256 requiredCollateralAmount = _getRequiredCollateralAmount(marketId, fillAmount, loanLtvBps);
        if (borrower.collateralAmount < requiredCollateralAmount) return false;

        return true;
    }

    function _validateIntents(
        LendIntent calldata lender,
        bytes calldata lenderSig,
        BorrowIntent calldata borrower,
        bytes calldata borrowerSig,
        bytes32 marketId,
        bool isLenderOnChain,
        bool isBorrowerOnChain
    ) internal view returns (bytes32 lendIntentHash, bytes32 borrowIntentHash) {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        uint256 nowTs = block.timestamp;

        if (nowTs > lender.expiry || nowTs > borrower.expiry) {
            revert ErrorsLib.IntentExpired();
        }

        lendIntentHash = IntentLib.hashLender(
            lender, domainSeparator(), LENDER_INTENT_TYPEHASH, CONDITION_TYPEHASH, HOOK_TYPEHASH
        );
        borrowIntentHash = IntentLib.hashBorrower(
            borrower, domainSeparator(), BORROWER_INTENT_TYPEHASH, CONDITION_TYPEHASH, HOOK_TYPEHASH
        );

        // Check used intent hashes - with special handling for partial fills
        if (isLenderOnChain && lender.allowPartialFill) {
            LendIntent storage storedIntent = $.onChainLendIntents[lendIntentHash];
            if (storedIntent.filledAmount >= storedIntent.amount) {
                revert ErrorsLib.IntentAlreadyUsed();
            }
        } else {
            if ($.usedIntentHashes[lendIntentHash]) {
                revert ErrorsLib.IntentAlreadyUsed();
            }
        }

        if ($.usedIntentHashes[borrowIntentHash]) {
            revert ErrorsLib.IntentAlreadyUsed();
        }

        if (isLenderOnChain) {
            if (!_isLendIntentOnChain(lendIntentHash)) revert ErrorsLib.IntentNotOnChain();
        } else {
            if (!IntentLib.verifySignature(lendIntentHash, lender.lender, lenderSig)) {
                revert ErrorsLib.InvalidSignature();
            }
        }

        if (isBorrowerOnChain) {
            if (!_isBorrowIntentOnChain(borrowIntentHash)) revert ErrorsLib.IntentNotOnChain();
        } else {
            if (!IntentLib.verifySignature(borrowIntentHash, borrower.borrower, borrowerSig)) {
                revert ErrorsLib.InvalidSignature();
            }
        }

        if (!_canMatchLoanIntents(lender, borrower, marketId)) {
            revert ErrorsLib.IncompatibleIntents();
        }
    }

    function _validateLenderIntent(LendIntent memory intent, bytes32 hash) internal view {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        ValidationLib.validateIntent(
            intent.amount,
            intent.expiry,
            intent.minFillAmount,
            0,
            intent.maxLtvBps,
            intent.minInterestRateBps,
            intent.validFromTimestamp,
            intent.filledAmount,
            intent.duration,
            intent.allowPartialFill,
            hash,
            $.usedIntentHashes,
            false,
            0,
            MAX_LTV_BPS,
            MAX_INTEREST_RATE_BPS,
            MAX_PROTOCOL_FEE_BPS
        );
    }

    function _validateBorrowerIntent(BorrowIntent memory intent, bytes32 hash) internal view {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        ValidationLib.validateIntent(
            intent.borrowAmount,
            intent.expiry,
            intent.minFillAmount,
            intent.minLtvBps,
            0,
            intent.maxInterestRateBps,
            intent.validFromTimestamp,
            0,
            intent.duration,
            intent.allowPartialFill,
            hash,
            $.usedIntentHashes,
            true,
            intent.matcherCommissionBps,
            MAX_LTV_BPS,
            MAX_INTEREST_RATE_BPS,
            MAX_PROTOCOL_FEE_BPS
        );
    }

    function _getRequiredCollateralAmount(bytes32 marketId, uint256 borrowAmount, uint256 customLtvBps)
        internal
        view
        returns (uint256 requiredCollateralAmount)
    {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        Market storage market = $.markets[marketId];
        uint256 ltvToUse = customLtvBps != 0 ? customLtvBps : market.ltvBps;
        uint256 price = _getValidatedPrice($.priceOracle, market.collateralToken, market.loanToken);

        uint256 denominator = price * ltvToUse;
        uint256 numerator = borrowAmount * ORACLE_PRICE_SCALE;
        numerator = numerator * BASIS_POINTS;
        requiredCollateralAmount = numerator / denominator;
    }

    function _isLendIntentOnChain(bytes32 hash) internal view returns (bool) {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        return $.onChainLendIntents[hash].lender != address(0);
    }

    function _isBorrowIntentOnChain(bytes32 hash) internal view returns (bool) {
        LendingStorageLib.LendingStorage storage $ = LendingStorageLib._getLendingStorage();
        return $.onChainBorrowIntents[hash].borrower != address(0);
    }
}
