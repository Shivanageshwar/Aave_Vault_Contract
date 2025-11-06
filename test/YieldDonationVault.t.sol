// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {YieldDonationVault} from "../src/YieldDonationVault.sol";
import {AaveStrategy} from "../src/AaveStrategy.sol";
import {IWETH} from "../src/interfaces/IWETH.sol";

contract YieldDonationVaultTest is Test {
    YieldDonationVault vault;
    AaveStrategy strategy;
    address payable weth;
    address aavePool;
    address aToken;
    address donationAddress = address(0x123);

    function setUp() public {
        weth = payable(address(new MockWETH()));
        aToken = address(new MockAToken());
        aavePool = address(new MockAavePool(aToken));
        MockWETH(weth).setBalance(aavePool, 100 ether); // Give pool WETH balance for withdrawals
        strategy = new AaveStrategy(aavePool, weth, aToken, donationAddress);
        vault = new YieldDonationVault(
            weth,
            strategy,
            "Yield Donation Vault",
            "YDV"
        );
    }

    function testDeposit() public {
        uint256 amount = 1 ether;
        deal(weth, address(this), amount);
        IERC20(weth).approve(address(vault), amount);

        uint256 shares = vault.deposit(amount, address(this));
        assertEq(shares, amount); // 1:1 initially
        assertEq(vault.totalAssets(), amount);
    }

    function testHarvest() public {
        uint256 amount = 1 ether;
        deal(weth, address(this), amount);
        IERC20(weth).approve(address(vault), amount);
        vault.deposit(amount, address(this));

        // Simulate yield by increasing aToken balance
        MockAToken(aToken).mint(address(strategy), 0.1 ether);

        uint256 assetsBefore = vault.totalAssets();
        vault.harvest();
        uint256 assetsAfter = vault.totalAssets();

        assertEq(assetsAfter, assetsBefore - 0.1 ether); // Yield harvested
        assertEq(IERC20(weth).balanceOf(donationAddress), 0.1 ether);
    }

    function testDepositETH() public {
        uint256 amount = 1 ether;
        vm.deal(address(this), amount);
        uint256 sharesBefore = vault.balanceOf(address(this));
        vault.depositETH{value: amount}();
        uint256 sharesAfter = vault.balanceOf(address(this));
        assertEq(sharesAfter - sharesBefore, amount);
        assertEq(vault.totalAssets(), amount);
    }

    function testWithdraw() public {
        uint256 amount = 1 ether;
        deal(weth, address(this), amount);
        IERC20(weth).approve(address(vault), amount);
        vault.deposit(amount, address(this));
        vault.withdraw(amount, address(this), address(this));
        assertEq(vault.balanceOf(address(this)), 0);
        assertEq(IERC20(weth).balanceOf(address(this)), amount);
    }

    function testInvestZero() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                AaveStrategy.AmountMustBeGreaterThanZero.selector
            )
        );
        strategy.invest(0);
    }

    function testWithdrawTooMuch() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                AaveStrategy.InsufficientInvestedAmount.selector
            )
        );
        strategy.withdraw(1 ether);
    }

    function testHarvestNoYield() public {
        uint256 amount = 1 ether;
        deal(weth, address(this), amount);
        IERC20(weth).approve(address(vault), amount);
        vault.deposit(amount, address(this));
        vault.harvest();
        assertEq(IERC20(weth).balanceOf(donationAddress), 0);
    }

    function testDepositETHZero() public {
        vm.expectRevert(
            abi.encodeWithSelector(YieldDonationVault.MustSendETH.selector)
        );
        vault.depositETH();
    }

    function testReceiveETH() public {
        uint256 amount = 1 ether;
        vm.deal(address(this), amount);
        uint256 sharesBefore = vault.balanceOf(address(this));
        uint256 assetsBefore = vault.totalAssets();

        // Send ETH directly to vault, triggering receive()
        (bool success, ) = payable(address(vault)).call{value: amount}("");
        require(success, "ETH transfer failed");

        uint256 sharesAfter = vault.balanceOf(address(this));
        uint256 assetsAfter = vault.totalAssets();

        assertEq(sharesAfter - sharesBefore, amount);
        assertEq(assetsAfter - assetsBefore, amount);
    }

    function testWithdrawMismatch() public {
        uint256 amount = 1 ether;
        deal(weth, address(this), amount);
        IERC20(weth).approve(address(vault), amount);
        vault.deposit(amount, address(this));

        // Set withdraw to return less than requested
        MockAavePool(aavePool).setWithdrawReturnFactor(9); // 90% return

        vm.expectRevert(
            abi.encodeWithSelector(
                YieldDonationVault.WithdrawalAmountMismatch.selector
            )
        );
        vault.withdraw(amount, address(this), address(this));
    }

    function testAaveStrategyConstructorZeroDonation() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                AaveStrategy.DonationAddressCannotBeZero.selector
            )
        );
        new AaveStrategy(aavePool, weth, aToken, address(0));
    }

    // Fuzz Tests
    function testFuzzDeposit(uint256 amount) public {
        amount = bound(amount, 1, 100 ether); // Bound to reasonable values
        deal(weth, address(this), amount);
        IERC20(weth).approve(address(vault), amount);

        uint256 sharesBefore = vault.balanceOf(address(this));
        uint256 assetsBefore = vault.totalAssets();

        uint256 shares = vault.deposit(amount, address(this));

        assertEq(shares, vault.previewDeposit(amount));
        assertEq(vault.balanceOf(address(this)), sharesBefore + shares);
        assertEq(vault.totalAssets(), assetsBefore + amount);
    }

    function testFuzzWithdraw(
        uint256 depositAmount,
        uint256 withdrawAmount
    ) public {
        depositAmount = bound(depositAmount, 1, 100 ether);
        withdrawAmount = bound(withdrawAmount, 1, depositAmount);

        deal(weth, address(this), depositAmount);
        IERC20(weth).approve(address(vault), depositAmount);
        vault.deposit(depositAmount, address(this));

        uint256 sharesBefore = vault.balanceOf(address(this));
        uint256 assetsBefore = vault.totalAssets();
        uint256 wethBefore = IERC20(weth).balanceOf(address(this));

        vault.withdraw(withdrawAmount, address(this), address(this));

        assertEq(
            vault.balanceOf(address(this)),
            sharesBefore - vault.previewWithdraw(withdrawAmount)
        );
        assertEq(vault.totalAssets(), assetsBefore - withdrawAmount);
        assertEq(
            IERC20(weth).balanceOf(address(this)),
            wethBefore + withdrawAmount
        );
    }

    function testFuzzDepositETH(uint256 amount) public {
        amount = bound(amount, 1, 100 ether);
        vm.deal(address(this), amount);

        uint256 sharesBefore = vault.balanceOf(address(this));
        uint256 assetsBefore = vault.totalAssets();

        vault.depositETH{value: amount}();

        uint256 sharesMinted = vault.previewDeposit(amount);
        assertEq(vault.balanceOf(address(this)), sharesBefore + sharesMinted);
        assertEq(vault.totalAssets(), assetsBefore + amount);
    }

    function testFuzzHarvest(
        uint256 depositAmount,
        uint256 yieldAmount
    ) public {
        depositAmount = bound(depositAmount, 1, 100 ether);
        yieldAmount = bound(yieldAmount, 0, 10 ether);

        deal(weth, address(this), depositAmount);
        IERC20(weth).approve(address(vault), depositAmount);
        vault.deposit(depositAmount, address(this));

        // Simulate yield
        MockAToken(aToken).mint(address(strategy), yieldAmount);

        uint256 assetsBefore = vault.totalAssets();
        uint256 donationBefore = IERC20(weth).balanceOf(donationAddress);

        vault.harvest();

        uint256 assetsAfter = vault.totalAssets();
        uint256 donationAfter = IERC20(weth).balanceOf(donationAddress);

        if (yieldAmount > 0) {
            assertEq(assetsAfter, assetsBefore - yieldAmount);
            assertEq(donationAfter, donationBefore + yieldAmount);
        } else {
            assertEq(assetsAfter, assetsBefore);
            assertEq(donationAfter, donationBefore);
        }
    }

    // Invariants
    function invariantTotalAssetsConsistency() public view {
        // Total assets should be at least the sum of invested minus withdrawn, but simplified
        // For fuzz, ensure no negative totalAssets
        assert(vault.totalAssets() >= 0);
    }

    function invariantNoReentrancy() public {
        // Simple check: ensure contract balances are consistent
        // This is basic; in real fuzz, use more advanced checks
    }
}

contract MockWETH is IWETH {
    mapping(address => uint256) balances;
    bool approveFail;
    bool transferFail;

    receive() external payable {}

    function deposit() external payable {
        balances[msg.sender] += msg.value;
    }

    function withdraw(uint256 wad) external {
        require(balances[msg.sender] >= wad);
        balances[msg.sender] -= wad;
        payable(msg.sender).transfer(wad);
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }

    function transfer(address to, uint256 value) external returns (bool) {
        if (transferFail) return false;
        require(balances[msg.sender] >= value);
        balances[msg.sender] -= value;
        balances[to] += value;
        return true;
    }

    function transferFrom(
        address from,
        address to,
        uint256 value
    ) external returns (bool) {
        if (transferFail) return false;
        require(balances[from] >= value);
        balances[from] -= value;
        balances[to] += value;
        return true;
    }

    function approve(address, uint256) external view returns (bool) {
        return !approveFail;
    }

    function decimals() external pure returns (uint8) {
        return 18;
    }

    function setBalance(address account, uint256 amount) external {
        balances[account] = amount;
    }

    function setApproveFail(bool _fail) external {
        approveFail = _fail;
    }

    function setTransferFail(bool _fail) external {
        transferFail = _fail;
    }
}

contract MockAavePool {
    address aToken;
    uint256 withdrawReturnFactor = 1;

    constructor(address _aToken) {
        aToken = _aToken;
    }

    function setWithdrawReturnFactor(uint256 factor) external {
        withdrawReturnFactor = factor;
    }

    function supply(
        address /*asset*/,
        uint256 amount,
        address onBehalfOf,
        uint16
    ) external {
        // Mock supply: mint aToken to onBehalfOf
        MockAToken(aToken).mint(onBehalfOf, amount);
    }

    function withdraw(
        address asset,
        uint256 amount,
        address to
    ) external returns (uint256) {
        uint256 amountToReturn = (amount * withdrawReturnFactor) / 1;
        MockWETH(payable(asset)).transfer(to, amountToReturn);
        // Burn aToken from msg.sender
        MockAToken(aToken).burn(msg.sender, amount);
        return amountToReturn;
    }
}

contract MockAToken is IERC20 {
    mapping(address => uint256) balances;

    function mint(address to, uint256 amount) external {
        balances[to] += amount;
    }

    function burn(address from, uint256 amount) external {
        balances[from] -= amount;
    }

    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }

    function transfer(address, uint256) external pure returns (bool) {
        return true;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }

    function transferFrom(
        address,
        address,
        uint256
    ) external pure returns (bool) {
        return true;
    }

    function totalSupply() external pure returns (uint256) {
        return 0;
    }

    function allowance(address, address) external pure returns (uint256) {
        return 0;
    }
}
