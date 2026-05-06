// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {NftMarketplace} from "../../src/NftMarketplace.sol";
import {MockNFT} from "../mocks/MockNFT.sol";
import {Test} from "forge-std/Test.sol";

contract NftMarketplaceHandler is Test {
    /*//////////////////////////////////////////////////////////////
                                STATE
    //////////////////////////////////////////////////////////////*/

    NftMarketplace public marketplace;
    MockNFT public nft;

    address public seller;
    address public buyer;
    uint256 public tokenId;

    /*//////////////////////////////////////////////////////////////
                            GHOST VARIABLES
    //////////////////////////////////////////////////////////////*/

    uint256 public ghost_expectedBalance;

    uint256 public ghost_totalEthIn;

    uint256 public ghost_totalEthOut;

    bool public ghost_isListed;

    uint256 public ghost_listingPrice;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(NftMarketplace _marketplace, MockNFT _nft) {
        marketplace = _marketplace;
        nft = _nft;

        seller = makeAddr("seller");
        buyer = makeAddr("buyer");

        vm.deal(seller, 1000 ether);
        vm.deal(buyer, 1000 ether);

        vm.prank(seller);
        tokenId = nft.mint(seller);

        vm.prank(seller);
        nft.setApprovalForAll(address(marketplace), true);
    }

    /*//////////////////////////////////////////////////////////////
                            ACTIONS
    //////////////////////////////////////////////////////////////*/

    function list(uint256 price) external {
        price = bound(price, 1, 100 ether);

        // Preconditions: token must be unlisted and seller must own it
        if (ghost_isListed) return;
        try nft.ownerOf(tokenId) returns (address owner) {
            if (owner != seller) return;
        } catch {
            return;
        }

        vm.prank(seller);
        marketplace.listNFT(address(nft), tokenId, price);

        // Update ghosts — call succeeded (would have reverted otherwise)
        ghost_isListed = true;
        ghost_listingPrice = price;
    }

    function buy() external {
        if (!ghost_isListed) return;

        (uint256 price, address _seller) = marketplace.listings(address(nft), tokenId);
        if (price == 0 || _seller == address(0)) return;

        // Ensure buyer has enough ETH and is not the seller
        if (buyer == _seller) return;
        if (buyer.balance < price) vm.deal(buyer, price);

        vm.prank(buyer);
        marketplace.buyNFT{value: price}(address(nft), tokenId);

        // Update ghosts — ETH entered the contract, proceeds credited to seller
        ghost_isListed = false;
        ghost_listingPrice = 0;
        ghost_expectedBalance += price;
        ghost_totalEthIn += price;

        // After a sale the buyer holds the NFT; to keep the system evolving,
        // swap roles so the new owner can re-list.
        address prevBuyer = buyer;
        buyer = seller;
        seller = prevBuyer;

        // Re-approve marketplace for the new seller
        vm.prank(seller);
        nft.setApprovalForAll(address(marketplace), true);
    }

    function cancel() external {
        if (!ghost_isListed) return;

        vm.prank(seller);
        marketplace.cancelListing(address(nft), tokenId);

        ghost_isListed = false;
        ghost_listingPrice = 0;
        // No ETH moves on cancel — ghost_expectedBalance unchanged
    }

    function update(uint256 newPrice) external {
        newPrice = bound(newPrice, 1, 100 ether);
        if (!ghost_isListed) return;

        // seller must still own token for updateListingPrice
        try nft.ownerOf(tokenId) returns (address owner) {
            if (owner != seller) return;
        } catch {
            return;
        }

        vm.prank(seller);
        marketplace.updateListingPrice(address(nft), tokenId, newPrice);

        ghost_listingPrice = newPrice;
        // No ETH moves on price update
    }

    function withdrawProceeds() external {
        uint256 amount = marketplace.proceeds(seller);
        if (amount == 0) return;

        vm.prank(seller);
        marketplace.withdrawProceeds();

        // ETH left the contract
        ghost_expectedBalance -= amount;
        ghost_totalEthOut += amount;
    }

    function withdrawProceedsAsBuyer() external {
        uint256 amount = marketplace.proceeds(buyer);
        if (amount == 0) return;

        vm.prank(buyer);
        marketplace.withdrawProceeds();

        ghost_expectedBalance -= amount;
        ghost_totalEthOut += amount;
    }
}
