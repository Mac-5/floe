// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8.20;

import {LendIntent, BorrowIntent, Market, Loan} from "../interfaces/ILendingTypes.sol";

/// @title LendingStorage
/// @notice ERC-7201 namespaced storage for the Floe Modular Lending protocol
/// @dev Implements ERC-7201 storage layout for safe upgrades
///      Namespace ID: floe.storage.LendingStorage
library LendingStorageLib {
    /// @dev Storage slot for LendingStorage namespace
    /// @dev Computed via: keccak256(abi.encode(uint256(keccak256("floe.storage.LendingStorage")) - 1)) & ~bytes32(uint256(0xff))
    /// @dev Verified by: script/ComputeSlots.s.sol
    //? @note 105145591606802344163712857337177573083809389982991602061787269343834227232000
    bytes32 internal constant LENDING_STORAGE_SLOT =
        0xe8764bbf0e6271e91784e9c270c3677040190f13325dc23c4114eba2201a4d00;

    //? @note Think of LendingStorage as a giant filing cabinet for a lending protocol. Just like a bank needs to keep track of all its customers, loans, and policies, this struct stores everything the Floe lending protocol needs to remember.
    struct LendingStorage {
        // ============ Markets ============
        /// @notice Maps market IDs to market metadata
        //? @note stores lending market details by ID
        mapping(bytes32 marketId => Market) markets;
        /// @notice List of all market IDs created
        //? @note keeps track of all created market IDs
        bytes32[] marketsCreated;

        // ============ Intents ============
        /// @notice Tracks lender intents posted on-chain
        //? @note stores lender intent details by intent hash
        mapping(bytes32 intentHash => LendIntent) onChainLendIntents;
        /// @notice Tracks borrower intents posted on-chain
        //? @note stores borrower intent details by intent hash
        mapping(bytes32 intentHash => BorrowIntent) onChainBorrowIntents;
        /// @notice Records whether a specific intent hash has been registered on-chain
        //? @note marks if an intent hash has been registered
        mapping(bytes32 intentHash => bool) registeredIntentHashes;
        /// @notice Records whether a specific intent hash has been used in a loan match
        //? @note marks if an intent hash has been used in a loan
        mapping(bytes32 intentHash => bool) usedIntentHashes;

        //! @audit ASSUMPTION 1 is there a risk of collision in the intent hashes? What happens if two different intents produce the same hash?

        // ============ Loans ============
        /// @notice Maps loan IDs to active or repaid loan data
        mapping(uint256 loanId => Loan) loans;
        /// @notice Maps users to their loan IDs
        mapping(address user => uint256[]) userToLoanIds;
        /// @notice Global counter for assigning unique loan IDs
        uint256 loanCounter;

        //! @audit ASSUMPTION 2 is the loanCounter sufficient to prevent ID collisions over time? What happens if it overflows? Or if the loanCounter is increased and the mapping still has old IDs? what can cause state inconsistencies?

        // ============ Protocol Config ============
        /// @notice Address that receives protocol fees
        address feeRecipient;
        /// @notice Address of the price oracle used for valuations
        //! @audit can the oracle be stale? what happens if it returns incorrect prices?
        address priceOracle;
        /// @notice Address of the contract that executes hooks
        address hookExecutor;
        /// @notice Address of the lending logics manager contract for delegation
        address logicsManager;
        /// @notice Flashloan fee in basis points (bps)
        //! @audit flashloan fee configuration - is there a risk of misconfiguration leading to zero or excessive fees?
        //! @audit how is the basis point set and validated? how much flexibility is there for changing it?
        uint256 flashloanFeeBps;
        /// @notice Buffer from liquidation threshold for collateral withdrawals (bps)
        uint256 withdrawalBufferBps;
        /// @notice Minimum gap required between borrower's initial LTV and lender's liquidation threshold (bps)
        uint256 minLtvGapBps;

        // ============ Domain Separator Cache ============
        /// @notice Cached domain separator for post-fork scenarios
        bytes32 cachedDomainSeparator;
        /// @notice Cached chain ID for post-fork scenarios
        uint256 cachedChainId;

        // ============ Reserved for Future Upgrades ============
        /// @dev Storage gap for future upgrades (49 slots reserved)
        uint256[49] __gap;
    }

    /// @notice Returns the storage pointer to the LendingStorage struct
    /// @return $ Storage pointer to LendingStorage
    function _getLendingStorage() internal pure returns (LendingStorage storage $) {
        assembly {
            $.slot := LENDING_STORAGE_SLOT
        }
    }
}

//@audit first pass done, few Assumptions noted.