// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {ErrorsLib} from "./ErrorsLib.sol";

/// @title ValidationLib
/// @notice Library for validating intent parameters
library ValidationLib {
    /// @notice Validates intent parameters for both registration and matching flows.
    /// @param amount The amount (lend: amount, borrow: borrowAmount)
    /// @param expiry The expiry timestamp
    /// @param minFillAmount The minimum fill amount
    /// @param minLtvBps The minimum LTV in basis points
    /// @param maxLtvBps The maximum LTV in basis points
    /// @param interestRateBps The interest rate in basis points
    /// @param validFromTimestamp The valid from timestamp
    /// @param filledAmount The filled amount (for lenders)
    /// @param duration The loan duration
    /// @param allowPartialFill Whether partial fills are allowed
    /// @param hash The intent hash
    /// @param intentHashes Mapping to check for duplicate intent hashes
    /// @param isBorrower Whether this is a borrower intent
    /// @param matcherCommissionBps The matcher commission in basis points
    /// @param maxLtv The maximum LTV allowed by protocol
    /// @param maxInterestRate The maximum interest rate allowed by protocol
    /// @param maxProtocolFee The maximum protocol fee allowed
    function validateIntent(
        uint256 amount,
        uint256 expiry,
        uint256 minFillAmount,
        uint256 minLtvBps,
        uint256 maxLtvBps,
        uint256 interestRateBps,
        uint256 validFromTimestamp,
        uint256 filledAmount,
        uint256 duration,
        bool allowPartialFill,
        bytes32 hash,
        mapping(bytes32 => bool) storage intentHashes,
        bool isBorrower,
        uint256 matcherCommissionBps,
        uint256 maxLtv,
        uint256 maxInterestRate,
        uint256 maxProtocolFee
    ) internal view {
        // Expiry checks
        if (block.timestamp > expiry) revert ErrorsLib.IntentExpired();

        // Amount > 0
        if (amount == 0) revert ErrorsLib.ZeroAmount();

        // LTV checks
        if (minLtvBps > 0 && maxLtvBps > 0) {
            if (minLtvBps > maxLtvBps) revert ErrorsLib.LtvOutOfBounds();
        }
        if ((minLtvBps > 0 && minLtvBps > maxLtv) || (maxLtvBps > 0 && maxLtvBps > maxLtv)) {
            revert ErrorsLib.LtvOutOfBounds();
        }

        // Interest rate checks
        if (interestRateBps == 0 || interestRateBps > maxInterestRate) {
            revert ErrorsLib.RateOutOfBounds();
        }

        // Min fill amount checks
        if (allowPartialFill && minFillAmount > amount) {
            revert ErrorsLib.MinFillAmountOutOfBounds();
        }

        // Valid-from timestamp checks
        if (validFromTimestamp > expiry) revert ErrorsLib.ValidFromAfterExpiry();

        // Intent hash deduplication check
        if (intentHashes[hash]) revert ErrorsLib.IntentAlreadyUsed();

        // Filled amount checks (relevant for lenders)
        if (filledAmount >= amount) revert ErrorsLib.FilledAmountOutOfBounds();

        // Duration > 0
        if (duration == 0) revert ErrorsLib.ZeroAmount();

        // Borrower-specific commission checks
        if (isBorrower && matcherCommissionBps > maxProtocolFee) {
            revert ErrorsLib.FeeOutOfBounds();
        }
    }
}
