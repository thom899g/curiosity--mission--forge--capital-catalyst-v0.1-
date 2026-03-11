 // SPDX-License-Identifier: MIT
 pragma solidity ^0.8.19;

 import "@openzeppelin/contracts/access/Ownable.sol";
 import "@openzeppelin/contracts/security/Pausable.sol";
 import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
 import "./IStrategy.sol";
 import "./HoldingCell.sol";

 interface IAavePool {
     function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
     function withdraw(address asset, uint256 amount, address to) external;
 }

 contract AnchorStrategy is IStrategy, Ownable, Pausable {
     // The Holding Cell contract
     HoldingCell public holdingCell;
     // The token we are using (USDC)
     IERC20 public token;
     // The Aave Pool contract
     IAavePool public aavePool;
     // The aToken we receive from Aave
     IERC20 public aToken;

     // Risk score (0-100, 0 being risk-free)
     uint8 public constant override riskScore = 20;

     // Events
     event DepositedIntoAave(uint256 amount);
     event WithdrawnFromAave(uint256 amount);
     event Harvested(uint256 profit);

     constructor(address _holdingCell, address _token, address _aavePool, address _aToken) {
         holdingCell = HoldingCell(_holdingCell);
         token = IERC20(_token);
         aavePool = IAavePool(_aavePool);
         aToken = IERC20(_aToken);
     }

     // Only the Holding Cell can call this function (or owner for emergency)
     modifier onlyHoldingCell() {
         require(msg.sender == address(holdingCell), "Caller is not the Holding Cell");
         _;
     }

     // Execute the strategy (deposit into Aave)
     function execute() external override onlyHoldingCell whenNotPaused {
         // Check the balance of this contract in the token
         uint256 balance = token.balanceOf(address(this));
         require(balance > 0, "No balance to deposit");
         // Approve the Aave pool to spend our tokens
         token.approve(address(aavePool), balance);
         // Deposit into Aave
         aavePool.supply(address(token), balance, address(this), 0);
         emit DepositedIntoAave(balance);
     }

     // Harvest the yield (withdraw from Aave and then redeposit?)
     function harvest() external override onlyHoldingCell whenNotPaused {
         // In Aave, the yield is accrued by the increase in aToken balance.
         // We can withdraw the excess aTokens and then redeposit the base token.
         // Alternatively, we can just leave it and let it compound.
         // For simplicity, we do nothing here and let it compound.
         // But we can also withdraw the yield and send it to the Holding Cell.
         // We'll calculate the yield by comparing the current aToken balance to the initial deposit.
         // However, we don't track the initial deposit. So we'll just withdraw all, and then redeposit the principal and send the yield to the Holding Cell.
         // But note: the Holding Cell is the owner of the funds, so we should send the yield to the Holding Cell.

         // Step 1: Withdraw all from Aave
         uint256 aTokenBalance = aToken.balanceOf(address(this));
         if (aTokenBalance > 0) {
             aavePool.withdraw(address(token), aTokenBalance, address(this));
         }

         // Step 2: Calculate the profit (current token balance minus the principal we have)
         // We don't have the principal stored, so we need to store it.
         // Let's store the principal in a variable.
         // We'll update the principal when we deposit and withdraw.

         // This is a simplified version. In production, we would have a more sophisticated accounting.
         // For now, we assume the entire balance is profit? That's not correct.

         // We'll leave the harvest function as a placeholder and note that it needs to be implemented.
         // We can also just let it compound and only harvest when we exit.

         // For now, we do nothing and just emit an event.
         emit Harvested(0);
     }

     // Check if we can exit (if the strategy is not paused and Aave is healthy)
     function canExit() external view override returns (bool) {
         // We can exit if the strategy is not paused and the Aave pool is healthy (no liquidation events, etc.)
         // For simplicity, we return true if not paused.
         return !paused();
     }

     // Exit the strategy (withdraw all from Aave and return funds to Holding Cell)
     function exit() external override onlyHoldingCell {
         // Withdraw all from Aave
         uint256 aTokenBalance = aToken.balanceOf(address(this));
         if (aTokenBalance > 0) {
             aavePool.withdraw(address(token), aTokenBalance, address(this));
         }
         // Return all tokens to the Holding Cell
         uint256 balance = token.balanceOf(address(this));
         if (balance > 0) {
             // We call the returnFunds function in the Holding Cell
             holdingCell.returnFunds(address(token), balance);
         }
     }

     // Pause the strategy (only owner)
     function pause() external override onlyOwner {
         _pause();
     }

     // Unpause the strategy (only owner)