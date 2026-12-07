// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import {iKWH} from "../src/iKWH.sol";
import {Vm, MockMinter} from "./Common.sol";

contract iKWHTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 private constant SALE_ALLOWANCE = 1_000_000e18;
    address private constant OWNER = address(0x0A11CE);
    address private constant ALICE = address(0xA1);
    address private constant BOB = address(0xB2);

    iKWH private token;
    MockMinter private minter;

    function setUp() public {
        token = new iKWH(OWNER);
        minter = new MockMinter();
    }

    function testInitialState() public view {
        require(token.owner() == OWNER, "owner");
        require(token.phase() == iKWH.Phase.Sale, "phase");
        require(token.burnCount() == 0, "burn count");
        require(token.totalBurned() == 0, "total burned");
        require(token.MAX_DESTINATION_LENGTH() == 256, "destination limit");
    }

    function testRegisterSaleOnlyOwnerAndOnlyOnce() public {
        vm.prank(ALICE);
        vm.expectRevert(iKWH.NotOwner.selector);
        token.registerSale(address(minter), SALE_ALLOWANCE);
        vm.prank(OWNER);
        vm.expectRevert(iKWH.InvalidMinter.selector);
        token.registerSale(ALICE, 1);
        vm.prank(OWNER);
        token.registerSale(address(minter), SALE_ALLOWANCE);
        vm.prank(OWNER);
        vm.expectRevert(iKWH.MinterAlreadySet.selector);
        token.registerSale(address(minter), 1);
    }

    function testMintOnlyMinterAndOnlyDuringSale() public {
        _wireMinter();

        vm.prank(ALICE);
        vm.expectRevert(iKWH.NotMinter.selector);
        token.mint(ALICE, 1);

        vm.prank(OWNER);
        vm.expectRevert(iKWH.NotMinter.selector);
        token.mint(OWNER, 1);

        vm.prank(address(minter));
        token.mint(ALICE, 100e18);
        require(token.balanceOf(ALICE) == 100e18, "mint failed");

        vm.prank(OWNER);
        token.finalizeSale();

        vm.prank(address(minter));
        vm.expectRevert(iKWH.SaleNotActive.selector);
        token.mint(ALICE, 1);
    }

    function testMintValidation() public {
        _wireMinter();

        vm.prank(address(minter));
        vm.expectRevert(iKWH.ZeroAmount.selector);
        token.mint(ALICE, 0);

        vm.prank(address(minter));
        vm.expectRevert(iKWH.ZeroAddress.selector);
        token.mint(address(0), 1);
    }

    function testSaleAllowanceCannotBeExceeded() public {
        _wireMinter();
        vm.prank(address(minter));
        token.mint(ALICE, SALE_ALLOWANCE);
        vm.prank(address(minter));
        vm.expectRevert(iKWH.AllowanceExceeded.selector);
        token.mint(ALICE, 1);
    }

    function testFinalizeSaleIsOwnerOnlyAndOneWay() public {
        vm.prank(ALICE);
        vm.expectRevert(iKWH.NotOwner.selector);
        token.finalizeSale();

        vm.prank(OWNER);
        token.finalizeSale();
        require(token.phase() == iKWH.Phase.Locked, "not locked");

        vm.prank(OWNER);
        vm.expectRevert(iKWH.InvalidPhase.selector);
        token.finalizeSale();
    }

    function testOpenMigrationRequiresLockedAndIsOneWay() public {
        vm.prank(OWNER);
        vm.expectRevert(iKWH.InvalidPhase.selector);
        token.openMigration();

        vm.prank(OWNER);
        token.finalizeSale();

        vm.prank(ALICE);
        vm.expectRevert(iKWH.NotOwner.selector);
        token.openMigration();

        vm.prank(OWNER);
        token.openMigration();
        require(token.phase() == iKWH.Phase.Migration, "not migration");

        vm.prank(OWNER);
        vm.expectRevert(iKWH.InvalidPhase.selector);
        token.openMigration();

        vm.prank(OWNER);
        vm.expectRevert(iKWH.InvalidPhase.selector);
        token.finalizeSale();
    }

    function testTransfersAndApprovalsDisabledInEveryPhase() public {
        _wireMinter();
        _mintTo(ALICE, 100e18);

        _assertTransfersDisabled();

        vm.prank(OWNER);
        token.finalizeSale();
        _assertTransfersDisabled();

        vm.prank(OWNER);
        token.openMigration();
        _assertTransfersDisabled();
    }

    function testNoPublicBurnFunctions() public {
        (bool burnSuccess,) = address(token).call(abi.encodeWithSignature("burn(uint256)", 1));
        require(!burnSuccess, "burn exists");

        (bool burnFromSuccess,) = address(token).call(abi.encodeWithSignature("burnFrom(address,uint256)", ALICE, 1));
        require(!burnFromSuccess, "burnFrom exists");
    }

    function testBurnForMigrationRequiresMigration() public {
        _wireMinter();
        _mintTo(ALICE, 100e18);

        vm.prank(ALICE);
        vm.expectRevert(iKWH.MigrationNotOpen.selector);
        token.burnForMigration(1, bytes("dest"));

        vm.prank(OWNER);
        token.finalizeSale();

        vm.prank(ALICE);
        vm.expectRevert(iKWH.MigrationNotOpen.selector);
        token.burnForMigration(1, bytes("dest"));
    }

    function testDestinationMustBeNonEmptyAndAtMost256Bytes() public {
        _wireMinter();
        _mintTo(ALICE, 100e18);
        _openMigration();

        vm.prank(ALICE);
        vm.expectRevert(iKWH.InvalidDestination.selector);
        token.burnForMigration(1, bytes(""));

        bytes memory tooLong = new bytes(257);
        vm.prank(ALICE);
        vm.expectRevert(iKWH.InvalidDestination.selector);
        token.burnForMigration(1, tooLong);

        vm.prank(ALICE);
        vm.expectRevert(iKWH.ZeroAmount.selector);
        token.burnForMigration(0, bytes("dest"));

        bytes memory maxLength = new bytes(256);
        vm.prank(ALICE);
        token.burnForMigration(1e18, maxLength);
        require(token.balanceOf(ALICE) == 99e18, "max length burn failed");
    }

    function testCannotBurnMoreThanBalance() public {
        _wireMinter();
        _mintTo(ALICE, 100e18);
        _openMigration();

        vm.prank(ALICE);
        vm.expectRevert();
        token.burnForMigration(101e18, bytes("dest"));
    }

    function testBurnUpdatesStateAndEmitsEvent() public {
        _wireMinter();
        _mintTo(ALICE, 100e18);
        _openMigration();

        bytes memory destination = bytes("slen1destination");
        vm.recordLogs();
        vm.prank(ALICE);
        token.burnForMigration(40e18, destination);

        require(token.balanceOf(ALICE) == 60e18, "balance after burn");
        require(token.totalSupply() == 60e18, "supply after burn");
        require(token.burnCount() == 1, "burn count");
        require(token.totalBurned() == 40e18, "total burned");

        Vm.Log[] memory logs = vm.getRecordedLogs();
        Vm.Log memory log = _findLog(logs, keccak256("MigrationBurn(uint256,address,uint256,bytes)"));
        require(log.emitter == address(token), "wrong emitter");
        require(log.topics.length == 3, "wrong topics");
        require(log.topics[1] == bytes32(uint256(1)), "wrong id");
        require(log.topics[2] == bytes32(uint256(uint160(ALICE))), "wrong holder");

        (uint256 amount, bytes memory decodedDestination) = abi.decode(log.data, (uint256, bytes));
        require(amount == 40e18, "wrong amount");
        require(keccak256(decodedDestination) == keccak256(destination), "wrong destination");

        vm.recordLogs();
        vm.prank(ALICE);
        token.burnForMigration(10e18, destination);

        require(token.burnCount() == 2, "second id");
        require(token.totalBurned() == 50e18, "second total burned");
        require(token.balanceOf(ALICE) == 50e18, "second balance");

        Vm.Log[] memory secondLogs = vm.getRecordedLogs();
        Vm.Log memory secondLog = _findLog(secondLogs, keccak256("MigrationBurn(uint256,address,uint256,bytes)"));
        require(secondLog.topics[1] == bytes32(uint256(2)), "second id topic");
    }

    function testOwnerCannotBurnSomeoneElsesTokens() public {
        _wireMinter();
        _mintTo(ALICE, 100e18);
        _openMigration();

        vm.prank(OWNER);
        vm.expectRevert();
        token.burnForMigration(100e18, bytes("dest"));
    }

    function _wireMinter() private {
        vm.prank(OWNER);
        token.registerSale(address(minter), SALE_ALLOWANCE);
    }

    function _mintTo(address to, uint256 amount) private {
        vm.prank(address(minter));
        token.mint(to, amount);
    }

    function _openMigration() private {
        vm.prank(OWNER);
        token.finalizeSale();
        vm.prank(OWNER);
        token.openMigration();
    }

    function _assertTransfersDisabled() private {
        vm.prank(ALICE);
        vm.expectRevert(iKWH.TransfersDisabled.selector);
        token.transfer(BOB, 1);

        vm.prank(ALICE);
        vm.expectRevert(iKWH.TransfersDisabled.selector);
        token.transfer(address(0), 1);

        vm.prank(ALICE);
        vm.expectRevert(iKWH.TransfersDisabled.selector);
        token.transfer(address(0xdEaD), 1);

        vm.prank(ALICE);
        vm.expectRevert(iKWH.TransfersDisabled.selector);
        token.approve(BOB, 1);

        vm.prank(ALICE);
        vm.expectRevert(iKWH.TransfersDisabled.selector);
        token.transferFrom(ALICE, BOB, 1);
    }

    function _findLog(Vm.Log[] memory logs, bytes32 topic0) private pure returns (Vm.Log memory) {
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].topics.length != 0 && logs[i].topics[0] == topic0) {
                return logs[i];
            }
        }
        revert("log not found");
    }
}
