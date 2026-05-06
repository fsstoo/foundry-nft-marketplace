// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test} from "forge-std/Test.sol";
import {NftMarketplace} from "../src/NftMarketplace.sol";
import {MockNFT} from "../test/mocks/MockNFT.sol";
import {RejectingReceiver} from "../test/mocks/RejectingReceiver.sol";

contract NftMarketplaceTest is Test {
    NftMarketplace marketplace;
    MockNFT nft;

    address seller = makeAddr("seller");
    address user = makeAddr("user");
    address buyer = makeAddr("buyer");

    uint256 constant LISTING_PRICE = 1 ether;
    uint256 constant NEW_PRICE = 2 ether;
    uint256 constant TOKEN_ID = 0;

    function setUp() public {
        marketplace = new NftMarketplace();
        nft = new MockNFT();

        vm.prank(seller);
        nft.mint(seller);

        vm.deal(buyer, 10 ether);
        vm.deal(user, 10 ether);
        vm.deal(seller, 10 ether);
    }

    /*//////////////////////////////////////////////////////////////
                            HELPERS / MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier nftListed() {
        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();
        _;
    }

    function _listAndBuy() internal {
        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();

        vm.prank(buyer);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);
    }

    /*//////////////////////////////////////////////////////////////
                                LIST NFT
    //////////////////////////////////////////////////////////////*/

    function testSellerCanListNFT() public {
        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();

        (uint256 price, address listedSeller) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(price, LISTING_PRICE);
        assertEq(listedSeller, seller);
    }

    function testListNFTEmitsEvent() public {
        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);

        vm.expectEmit(true, true, true, true);
        emit NftMarketplace.NftListed(seller, address(nft), TOKEN_ID, LISTING_PRICE);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();
    }

    function testNonOwnerCannotList() public {
        vm.prank(user);
        vm.expectRevert(NftMarketplace.NftMarketplace__InvalidOwner.selector);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
    }

    function testCannotListIfNotOwnerAnymore() public {
        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        nft.transferFrom(seller, user, TOKEN_ID);

        vm.expectRevert(NftMarketplace.NftMarketplace__InvalidOwner.selector);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();
    }

    function testPriceMustBeGreaterThanZero() public {
        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);

        vm.expectRevert(NftMarketplace.NftMarketplace__PriceCanNotBeZero.selector);
        marketplace.listNFT(address(nft), TOKEN_ID, 0);
        vm.stopPrank();
    }

    function testCannotListAlreadyListedNFT() public nftListed {
        vm.startPrank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__NftAlreadyListed.selector);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();
    }

    function testCannotListNotApprovedNFT() public {
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__NotApprovedForMarketplace.selector);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
    }

    function testListNFTWithOperatorApproval() public {
        vm.startPrank(seller);
        nft.setApprovalForAll(address(marketplace), true);
        marketplace.listNFT(address(nft), TOKEN_ID, LISTING_PRICE);
        vm.stopPrank();

        (uint256 price, address listedSeller) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(price, LISTING_PRICE);
        assertEq(listedSeller, seller);
    }

    function testSellerCanRelistAfterCancel() public nftListed {
        vm.startPrank(seller);
        marketplace.cancelListing(address(nft), TOKEN_ID);

        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, NEW_PRICE);
        vm.stopPrank();

        (uint256 price,) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(price, NEW_PRICE);
    }

    function testFuzz_ListNFT(uint256 price) public {
        price = bound(price, 1, type(uint128).max);

        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, price);
        vm.stopPrank();

        (uint256 storedPrice, address storedSeller) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(storedPrice, price);
        assertEq(storedSeller, seller);
    }

    // /*//////////////////////////////////////////////////////////////
    //                             BUY NFT
    // //////////////////////////////////////////////////////////////*/

    function testBuyerCanBuyNft() public nftListed {
        vm.prank(buyer);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);

        // NFT transferred to buyer
        assertEq(nft.ownerOf(TOKEN_ID), buyer);

        // Listing cleared
        (, address sellerAddress) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(sellerAddress, address(0));

        // Proceeds credited to seller
        assertEq(marketplace.proceeds(seller), LISTING_PRICE);
    }

    function testBuyNFTEmitsEvent() public nftListed {
        vm.prank(buyer);
        vm.expectEmit(true, true, true, true);
        emit NftMarketplace.NftBought(buyer, address(nft), TOKEN_ID, LISTING_PRICE);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);
    }

    function testListingDoesNotExist() public {
        vm.prank(buyer);
        vm.expectRevert(NftMarketplace.NftMarketplace__NftNotListed.selector);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);
    }

    function testCannotBuyOwnNFT() public nftListed {
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__SelfBuyNotAllowed.selector);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);
    }

    function testCannotBuyNFTWithIncorrectPrice() public nftListed {
        vm.prank(buyer);
        vm.expectRevert(NftMarketplace.NftMarketplace__IncorrectPrice.selector);
        marketplace.buyNFT{value: 3 ether}(address(nft), TOKEN_ID);
    }

    function testBuyRevertsWhenSellerTransferredNFT() public nftListed {
        vm.prank(seller);
        nft.transferFrom(seller, user, TOKEN_ID);

        vm.prank(buyer);
        vm.expectRevert(NftMarketplace.NftMarketplace__InvalidOwner.selector);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);

        (, address remainingSeller) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(remainingSeller, seller);
    }

    function testSellerCanCancelStaleListingAfterTransfer() public nftListed {
        vm.startPrank(seller);
        nft.transferFrom(seller, user, TOKEN_ID);
        marketplace.cancelListing(address(nft), TOKEN_ID);
        vm.stopPrank();

        (, address remainingSeller) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(remainingSeller, address(0));
    }

    function testBuyFailsIfApprovalRevoked() public nftListed {
        vm.prank(seller);
        nft.approve(address(0), TOKEN_ID); // revoke approval

        vm.prank(buyer);
        vm.expectRevert(NftMarketplace.NftMarketplace__NotApprovedForMarketplace.selector);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);
    }

    function testCannotBuyAlreadySoldNFT() public nftListed {
        vm.prank(buyer);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);

        vm.prank(user);
        vm.expectRevert(NftMarketplace.NftMarketplace__NftNotListed.selector);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), TOKEN_ID);
    }

    function testProceedsAccumulateAcrossMultipleSales() public {
        // Mint a second token to seller
        vm.prank(seller);
        nft.mint(seller); // tokenId 1

        // List and sell token 0
        vm.startPrank(seller);
        nft.approve(address(marketplace), 0);
        marketplace.listNFT(address(nft), 0, LISTING_PRICE);
        vm.stopPrank();

        vm.prank(buyer);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), 0);

        // List and sell token 1
        vm.startPrank(seller);
        nft.approve(address(marketplace), 1);
        marketplace.listNFT(address(nft), 1, LISTING_PRICE);
        vm.stopPrank();

        vm.prank(buyer);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), 1);

        assertEq(marketplace.proceeds(seller), 2 * LISTING_PRICE);
    }

    function testFuzz_BuyNFT(uint256 price) public {
        price = bound(price, 1, type(uint128).max);

        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, price);
        vm.stopPrank();

        vm.deal(buyer, price);

        vm.prank(buyer);
        marketplace.buyNFT{value: price}(address(nft), TOKEN_ID);

        assertEq(nft.ownerOf(TOKEN_ID), buyer);
        assertEq(marketplace.proceeds(seller), price);
    }

    function testFuzz_CannotBuyIncorrectPrice(uint256 price, uint256 payment) public {
        price = bound(price, 1, type(uint128).max);
        payment = bound(payment, 0, type(uint128).max);
        vm.assume(payment != price);

        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, price);
        vm.stopPrank();

        vm.deal(buyer, payment);

        vm.prank(buyer);
        vm.expectRevert(NftMarketplace.NftMarketplace__IncorrectPrice.selector);
        marketplace.buyNFT{value: payment}(address(nft), TOKEN_ID);
    }

    // /*//////////////////////////////////////////////////////////////
    //                         WITHDRAW PROCEEDS
    // //////////////////////////////////////////////////////////////*/

    function testSellerCanWithdrawProceeds() public {
        _listAndBuy();

        uint256 balanceBefore = seller.balance;

        vm.prank(seller);
        marketplace.withdrawProceeds();

        assertEq(seller.balance, balanceBefore + LISTING_PRICE);
        assertEq(marketplace.proceeds(seller), 0);
    }

    function testWithdrawRevertsIfNoProceeds() public {
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__NoProceeds.selector);
        marketplace.withdrawProceeds();
    }

    function testWithdrawClearsProceedsToZero() public {
        _listAndBuy();

        vm.prank(seller);
        marketplace.withdrawProceeds();

        assertEq(marketplace.proceeds(seller), 0);
    }

    function testWithdrawRevertsForAddressWithNoProceeds() public nftListed {
        vm.prank(user);
        vm.expectRevert(NftMarketplace.NftMarketplace__NoProceeds.selector);
        marketplace.withdrawProceeds();
    }

    function testCannotWithdrawTwice() public {
        _listAndBuy();

        vm.startPrank(seller);
        marketplace.withdrawProceeds();

        vm.expectRevert(NftMarketplace.NftMarketplace__NoProceeds.selector);
        marketplace.withdrawProceeds();
        vm.stopPrank();
    }

    function testFuzz_WithdrawProceeds(uint256 price) public {
        price = bound(price, 1, type(uint128).max);

        vm.startPrank(seller);
        nft.approve(address(marketplace), TOKEN_ID);
        marketplace.listNFT(address(nft), TOKEN_ID, price);
        vm.stopPrank();

        vm.deal(buyer, price);

        vm.prank(buyer);
        marketplace.buyNFT{value: price}(address(nft), TOKEN_ID);

        uint256 balanceBefore = seller.balance;

        vm.prank(seller);
        marketplace.withdrawProceeds();

        assertEq(seller.balance, balanceBefore + price);
        assertEq(marketplace.proceeds(seller), 0);
    }

    function testWithdrawRevertsIfReceiverRejectsETH() public {
        RejectingReceiver badReceiver = new RejectingReceiver();
        vm.deal(address(badReceiver), 10 ether);

        // badReceiver lists and sells their NFT
        vm.prank(address(badReceiver));
        nft.mint(address(badReceiver)); // tokenId 1

        vm.prank(address(badReceiver));
        nft.approve(address(marketplace), 1);

        vm.prank(address(badReceiver));
        marketplace.listNFT(address(nft), 1, LISTING_PRICE);

        vm.prank(buyer);
        marketplace.buyNFT{value: LISTING_PRICE}(address(nft), 1);

        assertEq(marketplace.proceeds(address(badReceiver)), LISTING_PRICE);

        // withdrawProceeds tries to send ETH to badReceiver,
        // badReceiver's receive() reverts, TransferFailed is thrown.
        // vm.prank lets us call as badReceiver directly — no wrapper needed.
        vm.prank(address(badReceiver));
        vm.expectRevert(NftMarketplace.NftMarketplace__TransferFailed.selector);
        marketplace.withdrawProceeds();
    }

    // /*//////////////////////////////////////////////////////////////
    //                         CANCEL LISTING
    // //////////////////////////////////////////////////////////////*/

    function testCancelListing() public nftListed {
        vm.prank(seller);
        marketplace.cancelListing(address(nft), TOKEN_ID);

        (, address sellerAddress) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(sellerAddress, address(0));
        assertEq(nft.ownerOf(TOKEN_ID), seller); // NFT stays with seller
    }

    function testCancelListingEmitsEvent() public nftListed {
        vm.prank(seller);
        vm.expectEmit(true, true, true, true);
        emit NftMarketplace.ListingCanceled(seller, address(nft), TOKEN_ID);
        marketplace.cancelListing(address(nft), TOKEN_ID);
    }

    function testCancelListingRevertsIfListingDoesNotExist() public {
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__NftNotListed.selector);
        marketplace.cancelListing(address(nft), TOKEN_ID);
    }

    function testCancelListingRevertsIfNotSeller() public nftListed {
        vm.prank(user);
        vm.expectRevert(NftMarketplace.NftMarketplace__NotSeller.selector);
        marketplace.cancelListing(address(nft), TOKEN_ID);
    }

    function testSellerCanCancelAfterTransferringNFT() public nftListed {
        vm.startPrank(seller);
        nft.transferFrom(seller, user, TOKEN_ID);

        marketplace.cancelListing(address(nft), TOKEN_ID); // must NOT revert
        vm.stopPrank();

        (, address sellerAddress) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(sellerAddress, address(0)); // listing wiped
    }

    // /*//////////////////////////////////////////////////////////////
    //                         UPDATE PRICE
    // //////////////////////////////////////////////////////////////*/

    function testUpdateListingPrice() public nftListed {
        vm.prank(seller);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, NEW_PRICE);

        (uint256 updatedPrice, address updatedSeller) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(updatedPrice, NEW_PRICE);
        assertEq(updatedSeller, seller);
    }

    function testUpdateListingPriceEmitsEvent() public nftListed {
        vm.prank(seller);
        vm.expectEmit(true, true, true, true);
        emit NftMarketplace.ListingPriceUpdated(seller, address(nft), TOKEN_ID, NEW_PRICE);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, NEW_PRICE);
    }

    function testUpdateListingRevertsIfListingDoesNotExist() public {
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__NftNotListed.selector);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, NEW_PRICE);
    }

    function testUpdateListingRevertsIfNotSeller() public nftListed {
        vm.prank(user);
        vm.expectRevert(NftMarketplace.NftMarketplace__NotSeller.selector);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, NEW_PRICE);
    }

    function testUpdateListingRevertsIfNotOwner() public nftListed {
        vm.startPrank(seller);
        nft.transferFrom(seller, user, TOKEN_ID);

        vm.expectRevert(NftMarketplace.NftMarketplace__InvalidOwner.selector);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, NEW_PRICE);
        vm.stopPrank();
    }

    function testUpdateListingRevertsIfZeroPrice() public nftListed {
        vm.prank(seller);
        vm.expectRevert(NftMarketplace.NftMarketplace__PriceCanNotBeZero.selector);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, 0);
    }

    function testFuzz_UpdateListingPrice(uint256 newPrice) public nftListed {
        newPrice = bound(newPrice, 1, type(uint128).max);

        vm.prank(seller);
        marketplace.updateListingPrice(address(nft), TOKEN_ID, newPrice);

        (uint256 storedPrice,) = marketplace.listings(address(nft), TOKEN_ID);
        assertEq(storedPrice, newPrice);
    }

    // /*//////////////////////////////////////////////////////////////
    //                             FALLBACK
    // //////////////////////////////////////////////////////////////*/

    function testDirectEthSendReverts() public {
        vm.prank(buyer);
        vm.expectRevert(NftMarketplace.NftMarketplace__DirectEthNotAllowed.selector);
        payable(address(marketplace)).transfer(1 ether);
    }

    function testFuzz_DirectEthSendAlwaysReverts(uint256 amount) public {
        amount = bound(amount, 1, type(uint128).max);
        vm.deal(buyer, amount);

        vm.prank(buyer);
        (bool success,) = address(marketplace).call{value: amount}("");
        assertFalse(success);
    }
}
