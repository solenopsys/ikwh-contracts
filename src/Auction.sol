// SPDX-License-Identifier: MIT
pragma solidity 0.8.37;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {pKWH} from "./pKWH.sol";

contract Auction is EIP712, ReentrancyGuard {
    using SafeERC20 for IERC20;

    bytes32 private constant INVITATION = keccak256("Invitation(uint256 round,address participant,address partner)");
    IERC20 public immutable usdc;
    pKWH public immutable token;
    address public immutable operator;
    address public immutable treasury;
    uint256 public latest;

    struct Round {
        uint64 startsAt;
        uint64 endsAt;
        uint256 supply;
        uint256 minimum;
        uint256 raised;
        uint256 settled;
        uint256 processed;
        bool finalized;
        string purpose;
    }

    struct Bid {
        uint256 amount;
        address partner;
    }

    mapping(uint256 round => Round) public rounds;
    mapping(uint256 round => mapping(address participant => Bid)) public bids;
    mapping(uint256 round => address[]) private participants;

    error InvalidConfiguration();
    error InvalidRound();
    error InvalidContribution();
    error InvalidInvitation();
    error NotOperator();

    event Opened(uint256 indexed round);
    event Contributed(uint256 indexed round, address indexed participant, address indexed partner, uint256 amount);
    event Finalized(uint256 indexed round, uint256 raised, uint256 minted);
    event Settled(
        uint256 indexed round, address indexed participant, address indexed partner, uint256 tokens, uint256 reward
    );

    constructor(IERC20 usdc_, pKWH token_, address operator_, address treasury_) EIP712("Solenopsys Auction", "1") {
        if (
            address(usdc_).code.length == 0 || address(token_).code.length == 0 || address(usdc_) == address(token_)
                || operator_ == address(0) || treasury_ == address(0)
        ) revert InvalidConfiguration();
        usdc = usdc_;
        token = token_;
        operator = operator_;
        treasury = treasury_;
    }

    function openAuction(uint64 startsAt, uint64 endsAt, uint256 supply, uint256 minimum, string calldata purpose)
        external
    {
        if (msg.sender != operator) revert NotOperator();
        if (
            (latest != 0 && !rounds[latest].finalized) || startsAt < block.timestamp || endsAt <= startsAt
                || supply < 10_000e18 || supply > 1_000_000e18 || minimum < 10e6 || minimum > 100e6
                || supply > token.mintAllowance(address(this)) || token.phase() != pKWH.Phase.Sale
                || bytes(purpose).length == 0 || bytes(purpose).length > 280
        ) revert InvalidRound();
        uint256 id = ++latest;
        Round storage round = rounds[id];
        round.startsAt = startsAt;
        round.endsAt = endsAt;
        round.supply = supply;
        round.minimum = minimum;
        round.purpose = purpose;
        emit Opened(id);
    }

    function participantCount(uint256 id) external view returns (uint256) {
        return participants[id].length;
    }

    function contribute(uint256 id, uint256 amount, address partner, bytes calldata signature) external nonReentrant {
        Round storage round = rounds[id];
        if (block.timestamp < round.startsAt || block.timestamp >= round.endsAt || amount < round.minimum) {
            revert InvalidContribution();
        }
        Bid storage bid = bids[id][msg.sender];
        if (bid.amount == 0) {
            bytes32 digest = _hashTypedDataV4(keccak256(abi.encode(INVITATION, id, msg.sender, partner)));
            if (partner == address(0) || ECDSA.recover(digest, signature) != operator) revert InvalidInvitation();
            bid.partner = partner;
            participants[id].push(msg.sender);
        } else if (partner != bid.partner) {
            revert InvalidInvitation();
        }
        bid.amount += amount;
        round.raised += amount;
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        emit Contributed(id, msg.sender, partner, amount);
    }

    function finalizeAuction(uint256 id) external nonReentrant {
        Round storage round = rounds[id];
        if (round.endsAt == 0 || block.timestamp < round.endsAt || round.finalized) revert InvalidRound();
        round.finalized = true;
        uint256 minted = round.raised == 0 ? 0 : round.supply;
        if (minted != 0) token.mint(keccak256(abi.encode(address(this), id)), address(this), minted);
        emit Finalized(id, round.raised, minted);
    }

    function settleBatch(uint256 id, uint256 limit) external nonReentrant {
        Round storage round = rounds[id];
        if (!round.finalized || limit == 0 || limit > 50) revert InvalidRound();
        uint256 end = Math.min(round.processed + limit, participants[id].length);
        uint256 proceeds;
        for (uint256 i = round.processed; i < end; ++i) {
            address participant = participants[id][i];
            Bid storage bid = bids[id][participant];
            uint256 before = round.settled;
            round.settled = before + bid.amount;
            uint256 tokens = Math.mulDiv(round.supply, round.settled, round.raised)
                - Math.mulDiv(round.supply, before, round.raised);
            uint256 reward = bid.amount / 10;
            proceeds += bid.amount - reward;
            if (tokens != 0) IERC20(address(token)).safeTransfer(participant, tokens);
            if (reward != 0) usdc.safeTransfer(bid.partner, reward);
            emit Settled(id, participant, bid.partner, tokens, reward);
        }
        round.processed = end;
        if (proceeds != 0) usdc.safeTransfer(treasury, proceeds);
    }
}
