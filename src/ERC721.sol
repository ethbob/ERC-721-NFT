// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC165, IERC721, IERC721Metadata, IERC721Receiver} from "./interfaces/IERC721.sol";

/// @title ERC721
/// @notice A from-scratch implementation of ERC-721 + ERC-165 (no OpenZeppelin import).
/// @dev Errors follow EIP-6093. All ownership changes (mint, transfer, burn) go through `_update`.
abstract contract ERC721 is IERC721Metadata {
    // ---------------------------------------------------------------------
    // Errors (EIP-6093)
    // ---------------------------------------------------------------------
    error ERC721InvalidOwner(address owner);
    error ERC721NonexistentToken(uint256 tokenId);
    error ERC721IncorrectOwner(address sender, uint256 tokenId, address owner);
    error ERC721InvalidSender(address sender);
    error ERC721InvalidReceiver(address receiver);
    error ERC721InsufficientApproval(address operator, uint256 tokenId);
    error ERC721InvalidApprover(address approver);
    error ERC721InvalidOperator(address operator);

    // ---------------------------------------------------------------------
    // Storage
    // ---------------------------------------------------------------------
    string private _name;
    string private _symbol;

    mapping(uint256 tokenId => address) private _owners;
    mapping(address owner => uint256) private _balances;
    mapping(uint256 tokenId => address) private _tokenApprovals;
    mapping(address owner => mapping(address operator => bool)) private _operatorApprovals;

    constructor(string memory name_, string memory symbol_) {
        _name = name_;
        _symbol = symbol_;
    }

    // ---------------------------------------------------------------------
    // ERC-165
    // ---------------------------------------------------------------------
    function supportsInterface(bytes4 interfaceId) public view virtual returns (bool) {
        return interfaceId == type(IERC165).interfaceId // 0x01ffc9a7
            || interfaceId == type(IERC721).interfaceId // 0x80ac58cd
            || interfaceId == type(IERC721Metadata).interfaceId; // 0x5b5e139f
    }

    // ---------------------------------------------------------------------
    // Metadata
    // ---------------------------------------------------------------------
    function name() public view virtual returns (string memory) {
        return _name;
    }

    function symbol() public view virtual returns (string memory) {
        return _symbol;
    }

    /// @notice baseURI + tokenId, e.g. "ipfs://<cid>/7". Empty string if no baseURI is set.
    function tokenURI(uint256 tokenId) public view virtual returns (string memory) {
        _requireOwned(tokenId);
        string memory base = _baseURI();
        return bytes(base).length > 0 ? string.concat(base, _toString(tokenId)) : "";
    }

    function _baseURI() internal view virtual returns (string memory) {
        return "";
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------
    function balanceOf(address owner) public view virtual returns (uint256) {
        if (owner == address(0)) revert ERC721InvalidOwner(address(0));
        return _balances[owner];
    }

    function ownerOf(uint256 tokenId) public view virtual returns (address) {
        return _requireOwned(tokenId);
    }

    function getApproved(uint256 tokenId) public view virtual returns (address) {
        _requireOwned(tokenId);
        return _tokenApprovals[tokenId];
    }

    function isApprovedForAll(address owner, address operator) public view virtual returns (bool) {
        return _operatorApprovals[owner][operator];
    }

    // ---------------------------------------------------------------------
    // Approvals
    // ---------------------------------------------------------------------
    /// @notice Approve `to` to move one token. Callable by the owner or an approved operator.
    function approve(address to, uint256 tokenId) public virtual {
        address owner = _requireOwned(tokenId);
        if (msg.sender != owner && !isApprovedForAll(owner, msg.sender)) {
            revert ERC721InvalidApprover(msg.sender);
        }
        _tokenApprovals[tokenId] = to;
        emit Approval(owner, to, tokenId);
    }

    /// @notice Approve or revoke `operator` for ALL of the caller's tokens (how marketplaces work).
    function setApprovalForAll(address operator, bool approved) public virtual {
        if (operator == address(0)) revert ERC721InvalidOperator(address(0));
        _operatorApprovals[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    // ---------------------------------------------------------------------
    // Transfers
    // ---------------------------------------------------------------------
    /// @notice Moves a token WITHOUT checking that a contract receiver can handle NFTs.
    ///         Sending to a contract that can't move NFTs locks the token forever.
    function transferFrom(address from, address to, uint256 tokenId) public virtual {
        if (to == address(0)) revert ERC721InvalidReceiver(address(0));
        address previousOwner = _update(to, tokenId, msg.sender);
        if (previousOwner != from) revert ERC721IncorrectOwner(from, tokenId, previousOwner);
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) public virtual {
        safeTransferFrom(from, to, tokenId, "");
    }

    /// @notice Same as transferFrom, but if `to` is a contract it must return the
    ///         onERC721Received selector, otherwise the whole transfer reverts.
    function safeTransferFrom(address from, address to, uint256 tokenId, bytes memory data) public virtual {
        transferFrom(from, to, tokenId);
        _checkOnERC721Received(msg.sender, from, to, tokenId, data);
    }

    // ---------------------------------------------------------------------
    // Internal logic
    // ---------------------------------------------------------------------
    /// @dev Single place where ownership changes. Mint: owner was address(0). Burn: `to` is address(0).
    ///      If `auth` is non-zero, checks that `auth` may move the token. Returns the previous owner.
    function _update(address to, uint256 tokenId, address auth) internal virtual returns (address) {
        address from = _owners[tokenId];

        if (auth != address(0)) {
            _checkAuthorized(from, auth, tokenId);
        }

        if (from != address(0)) {
            // Clear single-token approval: the new owner did not give it.
            delete _tokenApprovals[tokenId];
            unchecked {
                // Safe: from owns tokenId, so its balance is at least 1.
                _balances[from] -= 1;
            }
        }

        if (to != address(0)) {
            unchecked {
                // Safe: would need 2^256 tokens to overflow.
                _balances[to] += 1;
            }
        }

        _owners[tokenId] = to;
        emit Transfer(from, to, tokenId);
        return from;
    }

    function _mint(address to, uint256 tokenId) internal {
        if (to == address(0)) revert ERC721InvalidReceiver(address(0));
        address previousOwner = _update(to, tokenId, address(0));
        if (previousOwner != address(0)) revert ERC721InvalidSender(address(0));
    }

    function _safeMint(address to, uint256 tokenId) internal {
        _mint(to, tokenId);
        _checkOnERC721Received(msg.sender, address(0), to, tokenId, "");
    }

    /// @dev Burn with an authorization check (`auth` = who is trying to burn).
    function _burn(uint256 tokenId, address auth) internal {
        address previousOwner = _update(address(0), tokenId, auth);
        if (previousOwner == address(0)) revert ERC721NonexistentToken(tokenId);
    }

    function _isAuthorized(address owner, address spender, uint256 tokenId) internal view returns (bool) {
        return spender != address(0)
            && (owner == spender || isApprovedForAll(owner, spender) || _tokenApprovals[tokenId] == spender);
    }

    function _checkAuthorized(address owner, address spender, uint256 tokenId) internal view {
        if (!_isAuthorized(owner, spender, tokenId)) {
            if (owner == address(0)) revert ERC721NonexistentToken(tokenId);
            revert ERC721InsufficientApproval(spender, tokenId);
        }
    }

    function _requireOwned(uint256 tokenId) internal view returns (address owner) {
        owner = _owners[tokenId];
        if (owner == address(0)) revert ERC721NonexistentToken(tokenId);
    }

    /// @dev EOAs always accept. Contracts must return the magic selector. A revert reason from the
    ///      receiver is bubbled up as-is; an empty revert becomes ERC721InvalidReceiver.
    function _checkOnERC721Received(address operator, address from, address to, uint256 tokenId, bytes memory data)
        private
    {
        if (to.code.length == 0) return;
        try IERC721Receiver(to).onERC721Received(operator, from, tokenId, data) returns (bytes4 retval) {
            if (retval != IERC721Receiver.onERC721Received.selector) revert ERC721InvalidReceiver(to);
        } catch (bytes memory reason) {
            if (reason.length == 0) revert ERC721InvalidReceiver(to);
            assembly ("memory-safe") {
                revert(add(32, reason), mload(reason))
            }
        }
    }

    function _toString(uint256 value) internal pure returns (string memory) {
        if (value == 0) return "0";
        uint256 digits;
        for (uint256 tmp = value; tmp != 0; tmp /= 10) {
            ++digits;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            --digits;
            buffer[digits] = bytes1(uint8(48 + (value % 10)));
            value /= 10;
        }
        return string(buffer);
    }
}
