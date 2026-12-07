// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {iKWH} from "./iKWH.sol";

/// @notice One stage with a price that rises linearly with gross USDC raised.
contract StagedSale is ReentrancyGuard {
    using SafeERC20 for IERC20;
    IERC20 public immutable usdc;
    iKWH public immutable token;
    address public immutable treasury;
    address public immutable admin;
    uint256 public immutable cap;
    uint256 public immutable startPrice;
    uint256 public immutable endPrice;
    uint256 public immutable maxTokens;
    uint256 public totalRaised;
    uint256 public totalSold;
    bool public closed;

    error InvalidConfiguration();
    error InvalidAmount();
    error InvalidReferrer();
    error SoldOut();
    error SaleNotActive();
    error Slippage(uint256 quoted, uint256 minimum);
    error NotAdmin();

    event TokensPurchased(
        address indexed buyer, address indexed referrer, uint256 usdcAmount, uint256 tokenAmount, uint256 referralAmount
    );
    event SaleClosed();

    constructor(
        IERC20 usdc_,
        iKWH token_,
        address treasury_,
        address admin_,
        uint256 cap_,
        uint256 startPrice_,
        uint256 endPrice_
    ) {
        if (
            address(usdc_).code.length == 0 || address(token_).code.length == 0 || treasury_ == address(0)
                || admin_ == address(0) || cap_ == 0 || startPrice_ == 0 || endPrice_ < startPrice_
                || IERC20Metadata(address(usdc_)).decimals() != 6 || token_.phase() != iKWH.Phase.Sale
        ) revert InvalidConfiguration();
        // A single purchase of the entire cap at the starting price mints the most tokens.
        uint256 maximum = Math.mulDiv(cap_, 1e18, startPrice_);
        if (maximum == 0) revert InvalidConfiguration();
        usdc = usdc_;
        token = token_;
        treasury = treasury_;
        admin = admin_;
        cap = cap_;
        startPrice = startPrice_;
        endPrice = endPrice_;
        maxTokens = maximum;
    }

    function buy(uint256 usdcAmount, uint256 minTokensOut, address referrer)
        external
        nonReentrant
        returns (uint256 tokens)
    {
        if (closed || token.phase() != iKWH.Phase.Sale) revert SaleNotActive();
        if (usdcAmount == 0) revert InvalidAmount();
        if (referrer == address(0) || referrer == msg.sender) revert InvalidReferrer();
        tokens = _quote(usdcAmount);
        if (tokens == 0) revert InvalidAmount();
        if (tokens < minTokensOut) revert Slippage(tokens, minTokensOut);
        totalRaised += usdcAmount;
        totalSold += tokens;
        uint256 reward = usdcAmount / 10;
        if (reward != 0) usdc.safeTransferFrom(msg.sender, referrer, reward);
        usdc.safeTransferFrom(msg.sender, treasury, usdcAmount - reward);
        token.mint(msg.sender, tokens);
        emit TokensPurchased(msg.sender, referrer, usdcAmount, tokens, reward);
    }

    function quote(uint256 usdcAmount) external view returns (uint256) {
        if (closed || token.phase() != iKWH.Phase.Sale) revert SaleNotActive();
        return _quote(usdcAmount);
    }

    /// @notice USDC per iKWH (6 decimals), based on funds raised before the next purchase.
    function price() public view returns (uint256) {
        return startPrice + Math.mulDiv(endPrice - startPrice, totalRaised, cap);
    }

    function _quote(uint256 usdcAmount) private view returns (uint256) {
        if (usdcAmount > cap - totalRaised) revert SoldOut();
        return Math.mulDiv(usdcAmount, 1e18, price());
    }

    function close() external {
        if (msg.sender != admin) revert NotAdmin();
        if (closed) revert SaleNotActive();
        closed = true;
        emit SaleClosed();
    }
}
