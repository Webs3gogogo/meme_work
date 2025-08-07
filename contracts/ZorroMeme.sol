// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

//- 代币税功能： 每笔交易收0.5%的税，税收分配如下：
//  - 50% 分配给流动性池
//  - 30% 分配给开发团队
//  - 20% 用于市场营销和社区激励
//- 流动性池集成： 集成 Uniswap V2 流动性池，允许用户添加和移除流动性。
//- 交易限制功能：
//  - 单笔交易最大额度为 1000 Zorro
//  - 每日交易次数单地址限制为 200 次
//  - 单日交易总额限制为 5000 Zorro
//- 并且要有黑名单

interface IUniswapV2Factory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
}

interface IUniswapV2Router {

    function factory() external pure returns (address);

    function WETH() external pure returns (address);

    function addLiquidityETH(
        address token,
        uint amountTokenDesired,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external payable returns (uint amountToken, uint amountETH, uint liquidity);

    function removeLiquidityETH(
        address token,
        uint liquidity,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external returns (uint amountToken, uint amountETH);

    function swapExactTokensForETH(uint amountIn, uint amountOutMin, address[] calldata path, address to, uint deadline)
    external
    returns (uint[] memory amounts);
}

contract ZorroMeme is ERC20, Ownable {

    uint private TAX_RATE = 500; // 0.5% tax rate
    uint private LIQUIDITY_SHARE = 50; // 50% to liquidity
    uint private DEV_SHARE = 30; // 30% to development
    uint private MARKETING_SHARE = 20; // 20% to marketing
    uint private BURN_SHARE = 100; // 0.1% burn share
    uint private MAX_TRANSACTION_AMOUNT = 1000 * 10 ** decimals(); // Single order max transaction amount
    uint private DAILY_TRANSACTION_LIMIT = 200; // Daily transaction limit per address
    uint private DAILY_TOTAL_LIMIT = 5000 * 10 ** decimals(); // Daily total transaction limit

    mapping(address => uint256) private dailyTransactionCount; // Track daily transactions per address
    mapping(address => uint256) private dailyTotalAmount; // Track daily total amount per address
    mapping(address => uint256) private lastResetTimeStamps; // Track last reset timestamps per address
    address private uniswapV2Pair; // Uniswap V2 pair address for liquidity


    address public marketingWallet;
    address public liquidityPool;

    IUniswapV2Router public immutable uniswapRouter;


    constructor(address _marketingWallet, address _router) ERC20("ZorroMeme", "ZORRO") Ownable(msg.sender) {
        require(_marketingWallet != address(0), "Invalid marketing wallet address");
        marketingWallet = _marketingWallet;
        _mint(msg.sender, 1000000000 * 10 ** decimals());
        uniswapRouter = IUniswapV2Router(_router); // Uniswap V2 Router address
    }

    // 检查和重置特定用户的交易限制
    function checkAndResetLimits(address user) private {
        if (owner() == user) {
            return; // Owner 不受限制
        }
        // 检查是否过了一天，需要重置该用户的限额
        if (block.timestamp >= lastResetTimeStamps[user] + 1 days) {
            lastResetTimeStamps[user] = block.timestamp;
            dailyTransactionCount[user] = 0;
            dailyTotalAmount[user] = 0;
        }
    }

    function burn(uint256 value) external {
        _burn(msg.sender, value);
    }


    function transferFrom(address sender, address recipient, uint256 amount) public override returns (bool) {
        transfer(sender, recipient, amount);
        return true;
    }

    function transfer(address sender, address recipient, uint256 amount) internal {
        require(sender != address(0), "Transfer from zero");
        require(recipient != address(0), "Transfer to zero");
        require(balanceOf(sender) >= amount, "Insufficient balance");

        if (owner() != sender) {
            checkAndResetLimits(msg.sender);
            require(amount <= MAX_TRANSACTION_AMOUNT, "Exceeds max transaction amount");
            require(dailyTransactionCount[msg.sender] < DAILY_TRANSACTION_LIMIT, "Exceeds daily transaction limit");
            require(dailyTotalAmount[msg.sender] + amount <= DAILY_TOTAL_LIMIT, "Exceeds daily total limit");
        }

        uint256 tax = (amount * TAX_RATE) / 100000; // Calculate tax
        uint256 amountAfterTax = amount - tax;

        uint256 burnAmount = (amount * BURN_SHARE) / 100000; // Calculate burn amount
        if (burnAmount > 0) {
            _burn(sender, burnAmount); // Burn the specified amount
        }


        uint256 amountAfterBurn = amountAfterTax - burnAmount; // Calculate amount after burn
        _transfer(sender, recipient, amountAfterBurn); // Transfer the remaining amount
        emit Transfer(sender, recipient, amountAfterBurn); // Emit transfer event

        // Distribute tax
        uint256 liquidityTax = (tax * LIQUIDITY_SHARE) / 100;
        uint256 devTax = (tax * DEV_SHARE) / 100;
        uint256 marketingTax = (tax * MARKETING_SHARE) / 100;
        _addLiquidityAutomatically(sender, liquidityTax); // Add liquidity automatically
        _transfer(sender, marketingWallet, marketingTax);// Add marketing tax to marketing wallet
        _transfer(sender, owner(), devTax);// Add development tax to owner

        emit Transfer(sender, marketingWallet, marketingTax); // Emit marketing transfer event
        emit Transfer(sender, owner(), devTax); // Emit development transfer event

        dailyTransactionCount[msg.sender] += 1; // Increment daily transaction count
        dailyTotalAmount[msg.sender] += amount; // Increment daily total amount
    }

    // 创建流动性池并锁定 LP
    function createLiquidityPool(uint256 tokenAmount) external payable onlyOwner {
        require(liquidityPool == address(0), "LP already created");
        _approve(address(this), address(uniswapRouter), tokenAmount);

        uniswapRouter.addLiquidityETH{value: msg.value}(
            address(this),
            tokenAmount,
            0,
            0,
            owner(),
            block.timestamp + 300
        );

        liquidityPool = IUniswapV2Factory(uniswapRouter.factory()).createPair(address(this), uniswapRouter.WETH());
        // 建议将 LP 代币锁定（如发送到时间锁合约）
    }

    function addLiquidity(uint256 tokenAmount) external payable onlyOwner {
        _approve(address(this), address(uniswapRouter), tokenAmount);

        uniswapRouter.addLiquidityETH{value: msg.value}(
            address(this),
            tokenAmount,
            0,
            0,
            owner(),
            block.timestamp
        );
    }

    function removeLiquidity(uint256 liquidity) external onlyOwner {
        require(liquidity > 0, "invalid liquidity amount");

        // Approve the router to spend the liquidity tokens
        _approve(address(this), address(uniswapRouter), liquidity);

        // Remove liquidity from Uniswap
        (uint256 amountToken, uint256 amountETH) = uniswapRouter.removeLiquidityETH(
            address(this),
            liquidity,
            0,
            0,
            owner(),
            block.timestamp
        );

        // Transfer the removed tokens and ETH to the owner
        _transfer(address(this), owner(), amountToken);
        payable(owner()).transfer(amountETH);
    }

    function _addLiquidityAutomatically(address sender, uint256 tokenAmount) private {
        // 1. 将代币转入合约（需提前approve）
        _transfer(sender, address(this), tokenAmount);
        emit Transfer(sender, address(this), tokenAmount);

        // 2. 将代币拆分为两部分：一半兑换ETH，另一半用于配对
        uint256 half = tokenAmount / 2;
        uint256 ethAmount = _swapTokensForETH(half);

        // 3. 添加流动性
        _approve(address(this), address(uniswapRouter), half);
        uniswapRouter.addLiquidityETH{value: ethAmount}(
            address(this),
            half,
            0, 0, // 允许任意滑点
            marketingWallet, // LP代币发送到营销钱包（或锁定合约）
            block.timestamp
        );
    }

    function _swapTokensForETH(uint256 tokenAmount) private returns (uint256) {
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = uniswapRouter.WETH();

        _approve(address(this), address(uniswapRouter), tokenAmount);

        uint[] memory amounts = uniswapRouter.swapExactTokensForETH(
            tokenAmount,
            0, // 接受任意ETH数量
            path,
            address(this),
            block.timestamp
        );

        return amounts[1]; // 返回实际获得的ETH数量
    }

    receive() external payable {}
}
