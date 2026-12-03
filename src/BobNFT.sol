// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "./ERC721.sol";

/// @title BobNFT — "Bob Genesis" collection
/// @notice Paid public mint with a fixed supply and a per-wallet limit, holder burning,
///         owner-controlled metadata and withdrawal of mint proceeds.
contract BobNFT is ERC721 {
    uint256 public constant MAX_SUPPLY = 1000;
    uint256 public constant MAX_PER_WALLET = 5;
    uint256 public constant MINT_PRICE = 0.01 ether;

    address public owner;
    uint256 public totalMinted;
    uint256 public totalBurned;
    mapping(address => uint256) public mintedBy;
    string private _baseTokenURI;

    error NotOwner(address caller);
    error InvalidOwner(address newOwner);
    error ZeroQuantity();
    error SoldOut(uint256 requested, uint256 remaining);
    error WalletLimitExceeded(address wallet, uint256 requested, uint256 remaining);
    error WrongPayment(uint256 sent, uint256 required);
    error WithdrawFailed();

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event BaseURIUpdated(string newBaseURI);
    event Withdrawn(address indexed to, uint256 amount);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    constructor(address initialOwner, string memory baseURI_) ERC721("Bob Genesis", "BOBG") {
        if (initialOwner == address(0)) revert InvalidOwner(address(0));
        owner = initialOwner;
        _baseTokenURI = baseURI_;
        emit OwnershipTransferred(address(0), initialOwner);
    }

    /// @notice Mint `quantity` NFTs for exactly `quantity * MINT_PRICE`. Token ids start at 1.
    /// @dev Checks-Effects-Interactions: counters are updated BEFORE _safeMint calls
    ///      onERC721Received on a contract minter, so re-entering mint() cannot bypass the limits.
    function mint(uint256 quantity) external payable {
        if (quantity == 0) revert ZeroQuantity();

        uint256 remaining = MAX_SUPPLY - totalMinted;
        if (quantity > remaining) revert SoldOut(quantity, remaining);

        uint256 walletRemaining = MAX_PER_WALLET - mintedBy[msg.sender];
        if (quantity > walletRemaining) revert WalletLimitExceeded(msg.sender, quantity, walletRemaining);

        uint256 required = quantity * MINT_PRICE;
        if (msg.value != required) revert WrongPayment(msg.value, required);

        // Effects
        uint256 firstId = totalMinted + 1;
        totalMinted += quantity;
        mintedBy[msg.sender] += quantity;

        // Interactions
        for (uint256 i; i < quantity; ++i) {
            _safeMint(msg.sender, firstId + i);
        }
    }

    /// @notice Burn a token you own or are approved for.
    function burn(uint256 tokenId) external {
        _burn(tokenId, msg.sender);
        ++totalBurned;
    }

    function totalSupply() external view returns (uint256) {
        return totalMinted - totalBurned;
    }

    // ---------------------------------------------------------------------
    // Owner
    // ---------------------------------------------------------------------
    function setBaseURI(string calldata newBaseURI) external onlyOwner {
        _baseTokenURI = newBaseURI;
        emit BaseURIUpdated(newBaseURI);
    }

    /// @notice Sends all mint proceeds to `to`.
    function withdraw(address payable to) external onlyOwner {
        uint256 amount = address(this).balance;
        emit Withdrawn(to, amount);
        (bool ok,) = to.call{value: amount}("");
        if (!ok) revert WithdrawFailed();
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert InvalidOwner(address(0));
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }
}
