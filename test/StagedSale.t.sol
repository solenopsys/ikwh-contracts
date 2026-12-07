// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;
import {iKWH} from "../src/iKWH.sol";
import {StagedSale} from "../src/StagedSale.sol";
import {Vm, MockUSDC} from "./Common.sol";

contract StagedSaleTest {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant OWNER = address(0xA11CE);
    address constant BUYER = address(0xA1);
    address constant REF = address(0xB1);
    address constant REF2 = address(0xB2);
    address constant TREASURY = address(0x777);
    MockUSDC usdc;
    iKWH token;
    StagedSale sale;

    function setUp() public {
        usdc = new MockUSDC();
        token = new iKWH(OWNER);
        sale = new StagedSale(usdc, token, TREASURY, OWNER, 100e6, 25_000, 75_000);
        uint256 quota = sale.maxTokens();
        vm.prank(OWNER);
        token.registerSale(address(sale), quota);
        usdc.mint(BUYER, 1_000e6);
        vm.prank(BUYER);
        usdc.approve(address(sale), type(uint256).max);
    }

    function testPurchaseReferralAndRounding() public {
        vm.prank(BUYER);
        uint256 bought = sale.buy(1_000_009, 40 ether, REF);
        require(bought == 40.00036 ether && token.balanceOf(BUYER) == bought);
        require(usdc.balanceOf(REF) == 100_000 && usdc.balanceOf(TREASURY) == 900_009);
        require(sale.totalRaised() == 1_000_009 && sale.totalSold() == bought);
    }

    function testSeparateStageSameToken() public {
        vm.prank(BUYER);
        sale.buy(1e6, 0, REF);
        vm.prank(OWNER);
        sale.close();
        StagedSale next = new StagedSale(usdc, token, TREASURY, OWNER, 100e6, 40_000, 90_000);
        require(sale.price() == 25_500 && next.price() == 40_000 && next.totalRaised() == 0);
        uint256 quota = next.maxTokens();
        vm.prank(OWNER);
        token.registerSale(address(next), quota);
        vm.prank(BUYER);
        usdc.approve(address(next), 4e6);
        vm.prank(BUYER);
        next.buy(4e6, 0, REF2);
        require(token.balanceOf(BUYER) == 140 ether && usdc.balanceOf(REF2) == 400_000);
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.SaleNotActive.selector);
        sale.buy(1e6, 0, REF);
    }

    function testCapAndClose() public {
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.SoldOut.selector);
        sale.buy(101e6, 0, REF);
        vm.prank(BUYER);
        sale.buy(100e6, 0, REF);
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.SoldOut.selector);
        sale.buy(1, 0, REF);
        require(token.balanceOf(BUYER) == 4_000 ether && token.mintAllowance(address(sale)) == 0);
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.NotAdmin.selector);
        sale.close();
        vm.prank(OWNER);
        sale.close();
        vm.prank(OWNER);
        vm.expectRevert(StagedSale.SaleNotActive.selector);
        sale.close();
    }

    function testInvalidReferralAndSlippage() public {
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.InvalidReferrer.selector);
        sale.buy(1e6, 0, address(0));
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.InvalidReferrer.selector);
        sale.buy(1e6, 0, BUYER);
        vm.prank(BUYER);
        vm.expectRevert();
        sale.buy(1e6, 41 ether, REF);
        require(sale.totalRaised() == 0 && usdc.balanceOf(REF) == 0);
    }

    function testPaymentFailureRollsBack() public {
        vm.prank(BUYER);
        usdc.approve(address(sale), 100_000);
        vm.prank(BUYER);
        vm.expectRevert();
        sale.buy(1e6, 0, REF);
        require(
            usdc.balanceOf(REF) == 0 && usdc.balanceOf(TREASURY) == 0 && token.totalSupply() == 0
                && sale.totalRaised() == 0
        );
    }

    function testUnregisteredStageRollsBack() public {
        StagedSale next = new StagedSale(usdc, token, TREASURY, OWNER, 100e6, 40_000, 90_000);
        vm.prank(BUYER);
        usdc.approve(address(next), 1e6);
        vm.prank(BUYER);
        vm.expectRevert();
        next.buy(1e6, 0, REF);
        require(next.totalRaised() == 0 && usdc.balanceOf(REF) == 0);
    }

    function testMultipleStagesCanMintBeyondFirstStageQuota() public {
        vm.prank(BUYER);
        sale.buy(100e6, 0, REF);
        StagedSale next = new StagedSale(usdc, token, TREASURY, OWNER, 100e6, 25_000, 25_000);
        uint256 quota = next.maxTokens();
        vm.prank(OWNER);
        token.registerSale(address(next), quota);
        vm.prank(BUYER);
        usdc.approve(address(next), 100e6);
        vm.prank(BUYER);
        next.buy(100e6, 0, REF);
        require(token.totalSupply() == 8_000 ether);
        require(token.mintAllowance(address(sale)) == 0 && token.mintAllowance(address(next)) == 0);
        require(next.price() == 25_000);
    }

    function testPriceAcrossFullCampaign() public {
        uint256 cap = 355_000e6;
        StagedSale campaign = new StagedSale(usdc, token, TREASURY, OWNER, cap, 20_000, 120_000);
        uint256 quota = campaign.maxTokens();
        vm.prank(OWNER);
        token.registerSale(address(campaign), quota);
        address nextBuyer = address(0xBEEF);
        usdc.mint(BUYER, cap / 2);
        usdc.mint(nextBuyer, cap / 2);

        require(campaign.price() == 20_000);
        uint256 firstQuote = campaign.quote(cap / 2);
        require(firstQuote == 8_875_000 ether);
        vm.startPrank(BUYER);
        usdc.approve(address(campaign), cap / 2);
        require(campaign.buy(cap / 2, firstQuote, REF) == firstQuote);
        vm.stopPrank();

        require(campaign.price() == 70_000);
        uint256 nextQuote = campaign.quote(cap / 2);
        require(nextQuote == uint256(177_500e6) * 1e18 / 70_000);
        vm.startPrank(nextBuyer);
        usdc.approve(address(campaign), cap / 2);
        vm.expectRevert(abi.encodeWithSelector(StagedSale.Slippage.selector, nextQuote, firstQuote));
        campaign.buy(cap / 2, firstQuote, REF);
        require(campaign.buy(cap / 2, nextQuote, REF) == nextQuote);
        vm.stopPrank();

        require(campaign.totalRaised() == cap && campaign.price() == 120_000);
        require(campaign.totalSold() == firstQuote + nextQuote && token.balanceOf(nextBuyer) == nextQuote);
        require(usdc.balanceOf(TREASURY) == cap * 9 / 10 && usdc.balanceOf(REF) == cap / 10);
        vm.expectRevert(StagedSale.SoldOut.selector);
        campaign.quote(1);
    }

    function testInvalidPriceAndCap() public {
        vm.expectRevert(StagedSale.InvalidConfiguration.selector);
        new StagedSale(usdc, token, TREASURY, OWNER, 100e6, 0, 75_000);
        vm.expectRevert(StagedSale.InvalidConfiguration.selector);
        new StagedSale(usdc, token, TREASURY, OWNER, 100e6, 75_000, 25_000);
        vm.expectRevert(StagedSale.InvalidConfiguration.selector);
        new StagedSale(usdc, token, TREASURY, OWNER, 0, 25_000, 75_000);
    }

    function testFinalizationStopsPurchasesAndQuotes() public {
        vm.prank(OWNER);
        token.finalizeSale();
        vm.expectRevert(StagedSale.SaleNotActive.selector);
        sale.quote(1e6);
        vm.prank(BUYER);
        vm.expectRevert(StagedSale.SaleNotActive.selector);
        sale.buy(1e6, 0, REF);
    }

    function testFuzzPurchase(uint96 raw, uint96 nextRaw) public {
        uint256 amount = 1 + uint256(raw) % (100e6 - 1);
        uint256 quote = sale.quote(amount);
        vm.prank(BUYER);
        sale.buy(amount, quote, REF);
        require(token.balanceOf(BUYER) == quote && usdc.balanceOf(REF) == amount / 10);
        require(usdc.balanceOf(TREASURY) == amount - amount / 10 && sale.totalRaised() == amount);

        uint256 currentPrice = 25_000 + amount * 50_000 / 100e6;
        require(sale.price() == currentPrice);
        uint256 nextAmount = 1 + uint256(nextRaw) % (100e6 - amount);
        uint256 nextQuote = sale.quote(nextAmount);
        require(nextQuote == nextAmount * 1e18 / currentPrice);
        vm.prank(BUYER);
        require(sale.buy(nextAmount, nextQuote, REF) == nextQuote);
        require(sale.totalRaised() == amount + nextAmount && sale.totalSold() == quote + nextQuote);
        require(sale.totalSold() <= sale.maxTokens());
    }
}
