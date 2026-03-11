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