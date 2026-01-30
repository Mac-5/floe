// SPDX-License-Identifier: GPL-2.0-or-later
pragma solidity ^0.8;

library MathLib {
    function getFillAmount(
        uint256 lenderAvailableAmount,
        uint256 lenderMinFillAmount,
        uint256 borrowerRequestedAmount,
        uint256 borrowerMinFillAmount,
        bool lenderAllowPartialFill,
        bool borrowerAllowPartialFill
    ) internal pure returns (uint256) {
        // If minFillAmount is zero, treat as 'no partial fill wanted'

        //? assuming lenderMinfillAmount = 0 while borrowerMinfillAmount = 1
        //? lenderALlowPartialFill = false while borrowAllowPartialFill = default sol val ~ false
        if (lenderMinFillAmount == 0) lenderAllowPartialFill = false;
        if (borrowerMinFillAmount == 0) borrowerAllowPartialFill = false;

        // If borrower does not allow partial fill, only match if lender can provide full borrow amount and lender's min fill is satisfied

        //? if(!false ~ true){
        //? 
        //? }
        if (!borrowerAllowPartialFill) {
            if (lenderAvailableAmount >= borrowerRequestedAmount && lenderMinFillAmount <= borrowerRequestedAmount) {
                return borrowerRequestedAmount;
            } else {
                return 0;
            }
        }
        // If lender does not allow partial fill, only match if borrower's requested amount is exactly lender's available amount and borrower's min fill is satisfied
        if (!lenderAllowPartialFill) {
            if (borrowerRequestedAmount == lenderAvailableAmount && borrowerMinFillAmount <= lenderAvailableAmount) {
                return lenderAvailableAmount;
            } else {
                return 0;
            }
        }
        // Both allow partial fill: min(lenderAvailable, borrowerRequested), must satisfy both min fill constraints
        uint256 maxFill = min(lenderAvailableAmount, borrowerRequestedAmount);
        uint256 minFill = lenderMinFillAmount > borrowerMinFillAmount ? lenderMinFillAmount : borrowerMinFillAmount;
        if (maxFill < minFill) return 0;
        return maxFill;
    }

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
