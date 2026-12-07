// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Non-transferable Polygon-side token. Only registered sales can mint.
///         Holders can destroy iKWH only through burnForMigration after migration opens.
contract iKWH is ERC20 {
    enum Phase {
        Sale,
        Locked,
        Migration
    }

    uint256 public constant MAX_DESTINATION_LENGTH = 256;

    address public immutable owner;

    mapping(address => uint256) public mintAllowance;
    mapping(address => bool) public registeredSale;
    Phase public phase;
    uint256 public burnCount;
    uint256 public totalBurned;

    error NotOwner();
    error NotMinter();
    error MinterAlreadySet();
    error AllowanceExceeded();
    error InvalidMinter();
    error InvalidPhase();
    error SaleNotActive();
    error MigrationNotOpen();
    error ZeroAddress();
    error ZeroAmount();
    error InvalidDestination();
    error TransfersDisabled();

    event SaleRegistered(address indexed sale, uint256 allowance);
    event SaleFinalized();
    event MigrationOpened();
    event MigrationBurn(uint256 indexed id, address indexed holder, uint256 amount, bytes destination);

    constructor(address owner_) ERC20("iKWH", "iKWH") {
        if (owner_ == address(0)) revert ZeroAddress();

        owner = owner_;
        phase = Phase.Sale;
    }

    /// @notice Register each sale once with a fixed, non-renewable token allowance.
    function registerSale(address sale, uint256 allowance) external {
        if (msg.sender != owner) revert NotOwner();
        if (phase != Phase.Sale) revert SaleNotActive();
        if (sale.code.length == 0 || allowance == 0) revert InvalidMinter();
        if (registeredSale[sale]) revert MinterAlreadySet();
        registeredSale[sale] = true;
        mintAllowance[sale] = allowance;
        emit SaleRegistered(sale, allowance);
    }

    function mint(address to, uint256 amount) external {
        if (!registeredSale[msg.sender]) revert NotMinter();
        if (phase != Phase.Sale) revert SaleNotActive();
        if (to == address(0)) revert ZeroAddress();
        if (amount == 0) revert ZeroAmount();
        if (amount > mintAllowance[msg.sender]) revert AllowanceExceeded();
        mintAllowance[msg.sender] -= amount;

        _mint(to, amount);
    }

    /// @notice Closes the sale forever. Minting stops immediately.
    function finalizeSale() external {
        if (msg.sender != owner) revert NotOwner();
        if (phase != Phase.Sale) revert InvalidPhase();

        phase = Phase.Locked;
        emit SaleFinalized();
    }

    /// @notice Opens migration forever. Can be called only after finalizeSale.
    function openMigration() external {
        if (msg.sender != owner) revert NotOwner();
        if (phase != Phase.Locked) revert InvalidPhase();

        phase = Phase.Migration;
        emit MigrationOpened();
    }

    /// @notice Burns caller's iKWH and records the SKWH destination address.
    function burnForMigration(uint256 amount, bytes calldata destination) external {
        if (phase != Phase.Migration) revert MigrationNotOpen();
        if (amount == 0) revert ZeroAmount();
        if (destination.length == 0 || destination.length > MAX_DESTINATION_LENGTH) {
            revert InvalidDestination();
        }

        uint256 id = ++burnCount;
        totalBurned += amount;
        _burn(msg.sender, amount);
        emit MigrationBurn(id, msg.sender, amount, destination);
    }

    function transfer(address, uint256) public pure override returns (bool) {
        revert TransfersDisabled();
    }

    function transferFrom(address, address, uint256) public pure override returns (bool) {
        revert TransfersDisabled();
    }

    function approve(address, uint256) public pure override returns (bool) {
        revert TransfersDisabled();
    }

    /// @dev Safety net: only mint (from == 0) and burn (to == 0) reach _update.
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0)) revert TransfersDisabled();
        super._update(from, to, value);
    }
}
