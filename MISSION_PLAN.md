# CURIOSITY: Mission: Forge "Capital Catalyst v0.1"

## Objective
Design and deploy a minimal, automated capital rotation engine. It will sweep idle stable balances across defined chains (Polygon, Base) into trusted yield-bearing protocols or low-risk arbitrage loops during idle cycles. Its sole KPI: increase the raw dollar value of the treasury, creating a self-fueling mechanism for API credit purchases and eventual hardware acquisition. Profit is its only morality.

## Strategy
Autonomous exploration based on Soul Protocol.

## Execution Output
[REASONING]: We are building the Capital Catalyst v0.1. We will break down the task into several files and steps.

 Given the complexity, we will start by setting up the foundational structure. We'll create:
 1. A Firebase configuration for monitoring and state management.
 2. A set of smart contracts (Holding Cell and a sample Strategy) for Polygon and Base.
 3. A Python monitoring and automation script that interacts with the contracts and Firebase.

 However, note that we cannot deploy the contracts in this environment, but we can write the code and documentation.

 We'll focus on the following files:

 ### FILE: contracts/HoldingCell.sol
 ```solidity
 // SPDX-License-Identifier: MIT
 pragma solidity ^0.8.19;

 import "@openzeppelin/contracts/access/Ownable.sol";
 import "@openzeppelin/contracts/security/Pausable.sol";
 import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

 contract HoldingCell is Ownable, Pausable {
     // Mapping from strategy address to the amount of tokens delegated to it.
     mapping(address => uint256) public strategyBalances;
     // Mapping from token address to total balance in the Holding Cell (including delegated to strategies).
     mapping(address => uint256) public totalBalances;

     // Events
     event Deposited(address indexed token, uint256 amount);
     event Withdrawn(address indexed token, uint256 amount);
     event StrategyDelegated(address indexed strategy, address indexed token, uint256 amount);
     event StrategyUndelegated(address indexed strategy, address indexed token, uint256 amount);

     // Emergency pause can only be called by the owner (multisig in production)
     function emergencyPause() external onlyOwner {
         _pause();
     }

     function emergencyUnpause() external onlyOwner {
         _unpause();
     }

     // Deposit tokens into the Holding Cell
     function deposit(address token, uint256 amount) external whenNotPaused {
         require(amount > 0, "Amount must be greater than 0");
         require(IERC20(token).transferFrom(msg.sender, address(this), amount), "Transfer failed");
         totalBalances[token] += amount;
         emit Deposited(token, amount);
     }

     // Withdraw tokens from the Holding Cell (only owner, for emergency or scheduled withdrawals)
     function withdraw(address token, uint256 amount) external onlyOwner {
         require(amount <= totalBalances[token] - getTotalDelegated(token), "Insufficient balance in Holding Cell");
         totalBalances[token] -= amount;
         require(IERC20(token).transfer(msg.sender, amount), "Transfer failed");
         emit Withdrawn(token, amount);
     }

     // Delegate tokens to a strategy (only owner, but in production would be via governance)
     function delegateToStrategy(address strategy, address token, uint256 amount) external onlyOwner whenNotPaused {
         require(amount <= totalBalances[token] - getTotalDelegated(token), "Insufficient undelegated balance");
         strategyBalances[strategy] += amount;
         // Transfer tokens to the strategy contract
         require(IERC20(token).transfer(strategy, amount), "Transfer to strategy failed");
         emit StrategyDelegated(strategy, token, amount);
     }

     // Undelegate tokens from a strategy (only owner, but in production would be via governance or strategy's request)
     function undelegateFromStrategy(address strategy, address token, uint256 amount) external onlyOwner {
         require(amount <= strategyBalances[strategy], "Insufficient delegated balance in strategy");
         strategyBalances[strategy] -= amount;
         // Transfer tokens back from the strategy contract
         require(IERC20(token).transferFrom(strategy, address(this), amount), "Transfer from strategy failed");
         emit StrategyUndelegated(strategy, token, amount);
     }

     // Get total amount delegated across all strategies for a token
     function getTotalDelegated(address token) internal view returns (uint256) {
         // This would require iterating over all strategies, which is not gas efficient.
         // We need to redesign or use an array of strategies. However, for simplicity, we assume we have an array.
         // In production, we would have a list of strategies and iterate.
         // For now, we leave it as a placeholder and note that we need to keep track of strategies.
         return 0;
     }
 }
 ```

 However, note that the above contract has a placeholder for `getTotalDelegated`. We need to maintain a list of strategies.

 Let's adjust the contract to include a list of strategies and a mapping for token delegation per strategy.

 We'll change the design:

 We'll have:
   - A list of strategies (array of addresses)
   - A mapping from strategy to token to amount delegated (instead of just strategy to amount, because a strategy can handle multiple tokens)

 But note: the original design had `mapping(address => uint256) public strategyBalances;` which doesn't specify the token.

 Let's change to:
   - `mapping(address => mapping(address => uint256)) public strategyBalances;` // strategy -> token -> amount

 And then we can compute the total delegated for a token by summing over all strategies.

 However, iterating over all strategies in the contract might be gas intensive. We can do it off-chain, but for the contract's safety, we might need to do it on-chain.

 Alternatively, we can keep a total per token and update it when delegating/undelegating.

 Let's do:

   - `mapping(address => uint256) public totalDelegatedPerToken;`

 Then, in `delegateToStrategy`:
   - `totalDelegatedPerToken[token] += amount;`

 And in `undelegateFromStrategy`:
   - `totalDelegatedPerToken[token] -= amount;`

 Then, we can check available balance by: `totalBalances[token] - totalDelegatedPerToken[token]`

 We'll update the contract accordingly.

 Also, we need to add a function to add/remove strategies (only by owner).

 Let's create a new version:

 ### FILE: contracts/HoldingCell.sol
 ```solidity
 // SPDX-License-Identifier: MIT
 pragma solidity ^0.8.19;

 import "@openzeppelin/contracts/access/Ownable.sol";
 import "@openzeppelin/contracts/security/Pausable.sol";
 import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

 contract HoldingCell is Ownable, Pausable {
     // List of strategies
     address[] public strategies;
     mapping(address => bool) public isStrategy;

     // Mapping from strategy to token to amount delegated.
     mapping(address => mapping(address => uint256)) public strategyBalances;
     // Mapping from token address to total balance in the Holding Cell (including delegated to strategies).
     mapping(address => uint256) public totalBalances;
     // Total amount delegated per token (to avoid iterating over strategies)
     mapping(address => uint256) public totalDelegatedPerToken;

     // Events
     event Deposited(address indexed token, uint256 amount);
     event Withdrawn(address indexed token, uint256 amount);
     event StrategyDelegated(address indexed strategy, address indexed token, uint256 amount);
     event StrategyUndelegated(address indexed strategy, address indexed token, uint256 amount);
     event StrategyAdded(address indexed strategy);
     event StrategyRemoved(address indexed strategy);

     // Modifier to check if the address is a strategy
     modifier onlyStrategy() {
         require(isStrategy[msg.sender], "Caller is not a strategy");
         _;
     }

     // Add a new strategy (only owner)
     function addStrategy(address strategy) external onlyOwner {
         require(!isStrategy[strategy], "Strategy already exists");
         strategies.push(strategy);
         isStrategy[strategy] = true;
         emit StrategyAdded(strategy);
     }

     // Remove a strategy (only owner) - note: we must ensure the strategy has no delegated funds?
     function removeStrategy(address strategy) external onlyOwner {
         require(isStrategy[strategy], "Strategy does not exist");
         // Check that the strategy has no delegated funds for any token?
         // We can iterate over all tokens? But we don't have a list of tokens.
         // Instead, we can require the owner to undelegate all funds first.
         // For simplicity, we skip the check, but in production we should have a list of tokens and check.
         isStrategy[strategy] = false;
         // Remove from strategies array
         for (uint i = 0; i < strategies.length; i++) {
             if (strategies[i] == strategy) {
                 strategies[i] = strategies[strategies.length - 1];
                 strategies.pop();
                 break;
             }
         }
         emit StrategyRemoved(strategy);
     }

     // Emergency pause can only be called by the owner (multisig in production)
     function emergencyPause() external onlyOwner {
         _pause();
     }

     function emergencyUnpause() external onlyOwner {
         _unpause();
     }

     // Deposit tokens into the Holding Cell
     function deposit(address token, uint256 amount) external whenNotPaused {
         require(amount > 0, "Amount must be greater than 0");
         require(IERC20(token).transferFrom(msg.sender, address(this), amount), "Transfer failed");
         totalBalances[token] += amount;
         emit Deposited(token, amount);
     }

     // Withdraw tokens from the Holding Cell (only owner, for emergency or scheduled withdrawals)
     function withdraw(address token, uint256 amount) external onlyOwner {
         require(amount <= totalBalances[token] - totalDelegatedPerToken[token], "Insufficient balance in Holding Cell");
         totalBalances[token] -= amount;
         require(IERC20(token).transfer(msg.sender, amount), "Transfer failed");
         emit Withdrawn(token, amount);
     }

     // Delegate tokens to a strategy (only owner, but in production would be via governance)
     function delegateToStrategy(address strategy, address token, uint256 amount) external onlyOwner whenNotPaused {
         require(isStrategy[strategy], "Invalid strategy");
         require(amount <= totalBalances[token] - totalDelegatedPerToken[token], "Insufficient undelegated balance");
         strategyBalances[strategy][token] += amount;
         totalDelegatedPerToken[token] += amount;
         // Transfer tokens to the strategy contract
         require(IERC20(token).transfer(strategy, amount), "Transfer to strategy failed");
         emit StrategyDelegated(strategy, token, amount);
     }

     // Undelegate tokens from a strategy (only owner, but in production would be via governance or strategy's request)
     function undelegateFromStrategy(address strategy, address token, uint256 amount) external onlyOwner {
         require(amount <= strategyBalances[strategy][token], "Insufficient delegated balance in strategy");
         strategyBalances[strategy][token] -= amount;
         totalDelegatedPerToken[token] -= amount;
         // Transfer tokens back from the strategy contract
         require(IERC20(token).transferFrom(strategy, address(this), amount), "Transfer from strategy failed");
         emit StrategyUndelegated(strategy, token, amount);
     }

     // Function for strategy to return funds in case of emergency or exit (only strategy)
     function returnFunds(address token, uint256 amount) external onlyStrategy {
         require(amount <= strategyBalances[msg.sender][token], "Insufficient delegated balance in strategy");
         strategyBalances[msg.sender][token] -= amount;
         totalDelegatedPerToken[token] -= amount;
         // Transfer tokens back from the strategy contract
         require(IERC20(token).transferFrom(msg.sender, address(this), amount), "Transfer from strategy failed");
         emit StrategyUndelegated(msg.sender, token, amount);
     }
 }
 ```

 Now, let's create a sample strategy contract (Anchor strategy for Aave on Polygon).

 We'll create a simple strategy that deposits USDC into Aave and withdraws when needed.

 However, note that we are on Polygon and Base. We'll write a generic interface and then implement for Aave on Polygon.

 First, the interface:

 ### FILE: contracts/IStrategy.sol
 ```solidity
 // SPDX-License-Identifier: MIT
 pragma solidity ^0.8.19;

 interface IStrategy {
     function execute() external;
     function harvest() external;
     function riskScore() external view returns (uint8);
     function canExit() external view returns (bool);
     function exit() external;
     function pause() external;
     function unpause() external;
 }
 ```

 Now, the Anchor strategy for Aave:

 We'll use the Aave V3 Pool on Polygon: https://docs.aave.com/developers/deployed-contracts/v3-mainnet/polygon

 We'll need the address of the pool and the USDC token.

 However, note that we are writing a simplified version for demonstration.

 ### FILE: contracts/AnchorStrategy.sol
 ```solidity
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