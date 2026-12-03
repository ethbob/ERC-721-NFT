// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {BobNFT} from "../src/BobNFT.sol";
import {ERC721} from "../src/ERC721.sol";
import {
    GoodReceiver,
    WrongSelectorReceiver,
    RevertingReceiver,
    NonReceiver,
    ReentrantMinter,
    EthRejecter
} from "./mocks/Receivers.sol";

contract BobNFTTest is Test {
    BobNFT internal nft;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal operator = makeAddr("operator");

    uint256 internal constant PRICE = 0.01 ether;
    string internal constant BASE_URI = "ipfs://bafy-test/";

    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    function setUp() public {
        nft = new BobNFT(owner, BASE_URI);
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function _mintAs(address who, uint256 quantity) internal {
        vm.prank(who);
        nft.mint{value: quantity * PRICE}(quantity);
    }

    // ------------------------------------------------------------------
    // Deployment, metadata, ERC-165
    // ------------------------------------------------------------------
    function test_Metadata() public view {
        assertEq(nft.name(), "Bob Genesis");
        assertEq(nft.symbol(), "BOBG");
        assertEq(nft.owner(), owner);
        assertEq(nft.totalSupply(), 0);
    }

    function test_SupportsInterfaces() public view {
        assertTrue(nft.supportsInterface(0x01ffc9a7)); // ERC-165
        assertTrue(nft.supportsInterface(0x80ac58cd)); // ERC-721
        assertTrue(nft.supportsInterface(0x5b5e139f)); // ERC-721 Metadata
        assertFalse(nft.supportsInterface(0xffffffff)); // must be false per ERC-165
        assertFalse(nft.supportsInterface(0x36372b07)); // ERC-20, not supported
    }

    function test_RevertWhen_DeployWithZeroOwner() public {
        vm.expectRevert(abi.encodeWithSelector(BobNFT.InvalidOwner.selector, address(0)));
        new BobNFT(address(0), BASE_URI);
    }

    // ------------------------------------------------------------------
    // Mint
    // ------------------------------------------------------------------
    function test_Mint() public {
        vm.expectEmit(true, true, true, false, address(nft));
        emit Transfer(address(0), alice, 1);

        _mintAs(alice, 3);

        assertEq(nft.balanceOf(alice), 3);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.ownerOf(3), alice);
        assertEq(nft.totalMinted(), 3);
        assertEq(nft.mintedBy(alice), 3);
        assertEq(address(nft).balance, 3 * PRICE);
    }

    function test_IdsContinueAcrossMinters() public {
        _mintAs(alice, 2);
        _mintAs(bob, 1);
        assertEq(nft.ownerOf(3), bob);
    }

    function test_RevertWhen_MintZero() public {
        vm.expectRevert(BobNFT.ZeroQuantity.selector);
        vm.prank(alice);
        nft.mint(0);
    }

    function test_RevertWhen_Underpaying() public {
        vm.expectRevert(abi.encodeWithSelector(BobNFT.WrongPayment.selector, PRICE, 2 * PRICE));
        vm.prank(alice);
        nft.mint{value: PRICE}(2);
    }

    function test_RevertWhen_Overpaying() public {
        vm.expectRevert(abi.encodeWithSelector(BobNFT.WrongPayment.selector, 2 * PRICE, PRICE));
        vm.prank(alice);
        nft.mint{value: 2 * PRICE}(1);
    }

    function test_RevertWhen_WalletLimitExceeded() public {
        _mintAs(alice, 4);
        vm.expectRevert(abi.encodeWithSelector(BobNFT.WalletLimitExceeded.selector, alice, 2, 1));
        vm.prank(alice);
        nft.mint{value: 2 * PRICE}(2);
    }

    function test_RevertWhen_SoldOut() public {
        // 200 wallets x 5 = 1000 = MAX_SUPPLY
        for (uint256 i; i < 200; ++i) {
            address minter = address(uint160(0x10000 + i));
            vm.deal(minter, 1 ether);
            _mintAs(minter, 5);
        }
        assertEq(nft.totalMinted(), nft.MAX_SUPPLY());

        vm.expectRevert(abi.encodeWithSelector(BobNFT.SoldOut.selector, 1, 0));
        vm.prank(alice);
        nft.mint{value: PRICE}(1);
    }

    function test_MintToContractReceiver() public {
        GoodReceiver receiver = new GoodReceiver();
        receiver.mintFrom{value: PRICE}(nft, 1);
        assertEq(nft.ownerOf(1), address(receiver));
        assertEq(receiver.lastFrom(), address(0)); // mint comes "from" address(0)
    }

    function test_RevertWhen_MintToNonReceiverContract() public {
        NonReceiver nonReceiver = new NonReceiver();
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidReceiver.selector, address(nonReceiver)));
        nonReceiver.mintFrom{value: PRICE}(nft, 1);
    }

    function test_ReentrantMintCannotBypassWalletLimit() public {
        ReentrantMinter attacker = new ReentrantMinter(nft);
        vm.deal(address(attacker), 1 ether);

        // 5 + 1 re-entrant = 6 > limit, so the whole transaction must revert.
        vm.expectRevert(abi.encodeWithSelector(BobNFT.WalletLimitExceeded.selector, address(attacker), 1, 0));
        attacker.attack(5);

        // 4 + 1 re-entrant = 5 is within the limit and works: the counters were already updated.
        attacker.attack(4);
        assertEq(nft.balanceOf(address(attacker)), 5);
        assertEq(nft.mintedBy(address(attacker)), 5);
    }

    // ------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------
    function test_RevertWhen_OwnerOfNonexistent() public {
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721NonexistentToken.selector, 42));
        nft.ownerOf(42);
    }

    function test_RevertWhen_BalanceOfZeroAddress() public {
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidOwner.selector, address(0)));
        nft.balanceOf(address(0));
    }

    function test_TokenURI() public {
        _mintAs(alice, 1);
        assertEq(nft.tokenURI(1), "ipfs://bafy-test/1");
    }

    function test_TokenURIEmptyWithoutBaseURI() public {
        BobNFT bare = new BobNFT(owner, "");
        vm.prank(alice);
        bare.mint{value: PRICE}(1);
        assertEq(bare.tokenURI(1), "");
    }

    function test_RevertWhen_TokenURINonexistent() public {
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721NonexistentToken.selector, 1));
        nft.tokenURI(1);
    }

    function test_OwnerCanSetBaseURI() public {
        _mintAs(alice, 1);
        vm.prank(owner);
        nft.setBaseURI("https://api.bob.xyz/meta/");
        assertEq(nft.tokenURI(1), "https://api.bob.xyz/meta/1");
    }

    function test_RevertWhen_NonOwnerSetsBaseURI() public {
        vm.expectRevert(abi.encodeWithSelector(BobNFT.NotOwner.selector, alice));
        vm.prank(alice);
        nft.setBaseURI("x");
    }

    // ------------------------------------------------------------------
    // Approvals
    // ------------------------------------------------------------------
    function test_Approve() public {
        _mintAs(alice, 1);

        vm.expectEmit(true, true, true, false, address(nft));
        emit Approval(alice, bob, 1);

        vm.prank(alice);
        nft.approve(bob, 1);
        assertEq(nft.getApproved(1), bob);
    }

    function test_OperatorCanApprove() public {
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.setApprovalForAll(operator, true);

        vm.prank(operator);
        nft.approve(bob, 1);
        assertEq(nft.getApproved(1), bob);
    }

    function test_RevertWhen_StrangerApproves() public {
        _mintAs(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidApprover.selector, bob));
        vm.prank(bob);
        nft.approve(bob, 1);
    }

    function test_SetApprovalForAll() public {
        vm.expectEmit(true, true, false, true, address(nft));
        emit ApprovalForAll(alice, operator, true);

        vm.prank(alice);
        nft.setApprovalForAll(operator, true);
        assertTrue(nft.isApprovedForAll(alice, operator));

        vm.prank(alice);
        nft.setApprovalForAll(operator, false);
        assertFalse(nft.isApprovedForAll(alice, operator));
    }

    function test_RevertWhen_ApprovalForAllZeroOperator() public {
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidOperator.selector, address(0)));
        vm.prank(alice);
        nft.setApprovalForAll(address(0), true);
    }

    // ------------------------------------------------------------------
    // transferFrom
    // ------------------------------------------------------------------
    function test_TransferByOwner() public {
        _mintAs(alice, 1);

        vm.expectEmit(true, true, true, false, address(nft));
        emit Transfer(alice, bob, 1);

        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);

        assertEq(nft.ownerOf(1), bob);
        assertEq(nft.balanceOf(alice), 0);
        assertEq(nft.balanceOf(bob), 1);
    }

    function test_TransferByApprovedAddress() public {
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.approve(operator, 1);

        vm.prank(operator);
        nft.transferFrom(alice, bob, 1);
        assertEq(nft.ownerOf(1), bob);
    }

    function test_TransferByOperator() public {
        _mintAs(alice, 2);
        vm.prank(alice);
        nft.setApprovalForAll(operator, true);

        vm.startPrank(operator);
        nft.transferFrom(alice, bob, 1);
        nft.transferFrom(alice, bob, 2);
        vm.stopPrank();
        assertEq(nft.balanceOf(bob), 2);
    }

    function test_TransferClearsSingleApproval() public {
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.approve(operator, 1);

        vm.prank(alice);
        nft.transferFrom(alice, bob, 1);

        assertEq(nft.getApproved(1), address(0));
        // The old approved address can no longer move bob's token.
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InsufficientApproval.selector, operator, 1));
        vm.prank(operator);
        nft.transferFrom(bob, operator, 1);
    }

    function test_RevertWhen_StrangerTransfers() public {
        _mintAs(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InsufficientApproval.selector, bob, 1));
        vm.prank(bob);
        nft.transferFrom(alice, bob, 1);
    }

    function test_RevertWhen_WrongFrom() public {
        _mintAs(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721IncorrectOwner.selector, bob, 1, alice));
        vm.prank(alice);
        nft.transferFrom(bob, operator, 1);
    }

    function test_RevertWhen_TransferToZero() public {
        _mintAs(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidReceiver.selector, address(0)));
        vm.prank(alice);
        nft.transferFrom(alice, address(0), 1);
    }

    function test_RevertWhen_TransferNonexistent() public {
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721NonexistentToken.selector, 7));
        vm.prank(alice);
        nft.transferFrom(alice, bob, 7);
    }

    function test_TransferFromToNonReceiverContractSucceeds() public {
        // This is exactly why safeTransferFrom exists: the NFT is now stuck in a contract.
        _mintAs(alice, 1);
        NonReceiver sink = new NonReceiver();
        vm.prank(alice);
        nft.transferFrom(alice, address(sink), 1);
        assertEq(nft.ownerOf(1), address(sink));
    }

    // ------------------------------------------------------------------
    // safeTransferFrom
    // ------------------------------------------------------------------
    function test_SafeTransferToEOA() public {
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.safeTransferFrom(alice, bob, 1);
        assertEq(nft.ownerOf(1), bob);
    }

    function test_SafeTransferToReceiverPassesData() public {
        _mintAs(alice, 1);
        GoodReceiver receiver = new GoodReceiver();

        vm.prank(alice);
        nft.safeTransferFrom(alice, address(receiver), 1, "hello");

        assertEq(nft.ownerOf(1), address(receiver));
        assertEq(receiver.lastOperator(), alice);
        assertEq(receiver.lastFrom(), alice);
        assertEq(receiver.lastTokenId(), 1);
        assertEq(receiver.lastData(), bytes("hello"));
    }

    function test_RevertWhen_SafeTransferToNonReceiver() public {
        _mintAs(alice, 1);
        NonReceiver sink = new NonReceiver();
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidReceiver.selector, address(sink)));
        vm.prank(alice);
        nft.safeTransferFrom(alice, address(sink), 1);
    }

    function test_RevertWhen_SafeTransferWrongSelector() public {
        _mintAs(alice, 1);
        WrongSelectorReceiver r = new WrongSelectorReceiver();
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InvalidReceiver.selector, address(r)));
        vm.prank(alice);
        nft.safeTransferFrom(alice, address(r), 1);
    }

    function test_RevertWhen_ReceiverRevertsReasonBubblesUp() public {
        _mintAs(alice, 1);
        RevertingReceiver r = new RevertingReceiver();
        vm.expectRevert(bytes("no NFTs please"));
        vm.prank(alice);
        nft.safeTransferFrom(alice, address(r), 1);
    }

    // ------------------------------------------------------------------
    // Burn
    // ------------------------------------------------------------------
    function test_BurnByOwner() public {
        _mintAs(alice, 2);

        vm.expectEmit(true, true, true, false, address(nft));
        emit Transfer(alice, address(0), 1);

        vm.prank(alice);
        nft.burn(1);

        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.totalSupply(), 1);
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721NonexistentToken.selector, 1));
        nft.ownerOf(1);
    }

    function test_BurnByOperator() public {
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.setApprovalForAll(operator, true);
        vm.prank(operator);
        nft.burn(1);
        assertEq(nft.totalSupply(), 0);
    }

    function test_RevertWhen_StrangerBurns() public {
        _mintAs(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721InsufficientApproval.selector, bob, 1));
        vm.prank(bob);
        nft.burn(1);
    }

    function test_RevertWhen_BurnNonexistent() public {
        vm.expectRevert(abi.encodeWithSelector(ERC721.ERC721NonexistentToken.selector, 9));
        vm.prank(alice);
        nft.burn(9);
    }

    function test_BurnedIdIsNeverReminted() public {
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.burn(1);
        _mintAs(bob, 1);
        assertEq(nft.ownerOf(2), bob); // next id, not 1
    }

    // ------------------------------------------------------------------
    // Owner: withdraw, ownership
    // ------------------------------------------------------------------
    function test_Withdraw() public {
        _mintAs(alice, 5);
        address payable treasury = payable(makeAddr("treasury"));

        vm.prank(owner);
        nft.withdraw(treasury);

        assertEq(treasury.balance, 5 * PRICE);
        assertEq(address(nft).balance, 0);
    }

    function test_RevertWhen_NonOwnerWithdraws() public {
        _mintAs(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(BobNFT.NotOwner.selector, alice));
        vm.prank(alice);
        nft.withdraw(payable(alice));
    }

    function test_RevertWhen_WithdrawRecipientRejectsEth() public {
        _mintAs(alice, 1);
        EthRejecter rejecter = new EthRejecter();
        vm.expectRevert(BobNFT.WithdrawFailed.selector);
        vm.prank(owner);
        nft.withdraw(payable(address(rejecter)));
    }

    function test_TransferOwnership() public {
        vm.prank(owner);
        nft.transferOwnership(alice);
        assertEq(nft.owner(), alice);

        vm.expectRevert(abi.encodeWithSelector(BobNFT.NotOwner.selector, owner));
        vm.prank(owner);
        nft.setBaseURI("x");
    }

    function test_RevertWhen_TransferOwnershipToZero() public {
        vm.expectRevert(abi.encodeWithSelector(BobNFT.InvalidOwner.selector, address(0)));
        vm.prank(owner);
        nft.transferOwnership(address(0));
    }

    // ------------------------------------------------------------------
    // Fuzz
    // ------------------------------------------------------------------
    function testFuzz_MintQuantity(uint256 quantity) public {
        quantity = bound(quantity, 1, 5);
        _mintAs(alice, quantity);
        assertEq(nft.balanceOf(alice), quantity);
        assertEq(address(nft).balance, quantity * PRICE);
    }

    function testFuzz_WrongPaymentAlwaysReverts(uint256 quantity, uint256 sent) public {
        quantity = bound(quantity, 1, 5);
        sent = bound(sent, 0, 10 ether);
        vm.assume(sent != quantity * PRICE);
        vm.expectRevert(abi.encodeWithSelector(BobNFT.WrongPayment.selector, sent, quantity * PRICE));
        vm.prank(alice);
        nft.mint{value: sent}(quantity);
    }

    function testFuzz_TransferToAnyEOA(address to) public {
        vm.assume(to != address(0) && to != alice && to.code.length == 0);
        _mintAs(alice, 1);
        vm.prank(alice);
        nft.safeTransferFrom(alice, to, 1);
        assertEq(nft.ownerOf(1), to);
        assertEq(nft.balanceOf(to), 1);
        assertEq(nft.balanceOf(alice), 0);
    }
}
