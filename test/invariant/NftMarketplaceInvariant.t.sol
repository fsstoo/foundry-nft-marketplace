// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";

import {NftMarketplace} from "../../src/NftMarketplace.sol";
import {MockNFT} from "../mocks/MockNFT.sol";
import {NftMarketplaceHandler} from "../invariant/NftMarketplaceHandler.t.sol";

contract NftMarketplaceInvariant is StdInvariant, Test {
    NftMarketplace marketplace;
    MockNFT nft;
    NftMarketplaceHandler handler;

    function setUp() public {
        marketplace = new NftMarketplace();
        nft = new MockNFT();

        handler = new NftMarketplaceHandler(marketplace, nft);

        targetContract(address(handler));
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 1 — ETH SOLVENCY (most important)
    //////////////////////////////////////////////////////////////*/

    /// @notice The marketplace's actual ETH balance must always exactly equal
    ///         the handler's ghost balance — i.e. the sum of ETH that entered
    ///         via buyNFT minus ETH that left via withdrawProceeds.
    function invariant_contractBalanceMatchesGhost() public view {
        assertEq(address(marketplace).balance, handler.ghost_expectedBalance());
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 2 — ETH CONSERVATION
    //////////////////////////////////////////////////////////////*/

    /// @notice Every wei that entered must be accounted for: either still
    ///         held by the contract or already paid out to sellers.
    ///         ethIn == ethOut + currentBalance must always hold.
    function invariant_ethConservation() public view {
        assertEq(handler.ghost_totalEthIn(), handler.ghost_totalEthOut() + address(marketplace).balance);
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 3 — PROCEEDS <= BALANCE
    //////////////////////////////////////////////////////////////*/

    /// @notice The contract must always hold enough ETH to pay out all
    ///         pending proceeds. Proceeds owed to seller + buyer combined
    ///         must never exceed what the contract actually holds.
    function invariant_proceedsAlwaysCoveredByBalance() public view {
        uint256 sellerProceeds = marketplace.proceeds(handler.seller());
        uint256 buyerProceeds = marketplace.proceeds(handler.buyer());
        uint256 totalOwed = sellerProceeds + buyerProceeds;

        assertLe(totalOwed, address(marketplace).balance);
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 4 — NO ZERO-PRICE LISTINGS
    //////////////////////////////////////////////////////////////*/

    /// @notice If a listing exists for the tracked token, its price must be > 0.
    ///         The contract enforces this at listNFT and updateListingPrice.
    function invariant_noZeroPriceListing() public view {
        (uint256 price, address _seller) = marketplace.listings(address(nft), handler.tokenId());
        if (_seller != address(0)) {
            assertGt(price, 0);
        }
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 5 — LISTING SELLER CONSISTENCY
    //////////////////////////////////////////////////////////////*/

    /// @notice If price > 0 in a listing, seller must also be non-zero.
    ///         Corrupt storage where price is set but seller is zero would
    ///         indicate a bug in listing creation or deletion.
    function invariant_listingPriceAndSellerAreConsistent() public view {
        (uint256 price, address _seller) = marketplace.listings(address(nft), handler.tokenId());
        assertEq(price > 0, _seller != address(0));
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 6 — MARKETPLACE NEVER HOLDS NFTs
    //////////////////////////////////////////////////////////////*/

    /// @notice The marketplace must never become the ERC-721 owner of any token.
    ///         Transfers go directly seller → buyer via safeTransferFrom.
    function invariant_marketplaceNeverOwnsNFT() public view {
        assertEq(nft.balanceOf(address(marketplace)), 0);
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 7 — TRACKED TOKEN ALWAYS HAS AN OWNER
    //////////////////////////////////////////////////////////////*/

    /// @notice The tracked token must always be owned by someone.
    ///         ownerOf() should never revert or return address(0) for a
    ///         minted token — if it does, the NFT was burned or corrupted.
    function invariant_tokenAlwaysHasOwner() public view {
        address owner = nft.ownerOf(handler.tokenId());
        assertNotEq(owner, address(0));
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 8 — GHOST LISTING STATE MATCHES CONTRACT
    //////////////////////////////////////////////////////////////*/

    /// @notice The handler's ghost listing state must match the contract.
    ///         If ghost says listed, contract must have a non-zero seller.
    ///         If ghost says not listed, contract must have a zero seller.
    ///         Divergence means the handler has a bookkeeping bug — which
    ///         would silently invalidate all other invariants.
    function invariant_ghostListingStateMatchesContract() public view {
        (, address _seller) = marketplace.listings(address(nft), handler.tokenId());
        bool contractIsListed = (_seller != address(0));

        assertEq(handler.ghost_isListed(), contractIsListed);
    }

    /*//////////////////////////////////////////////////////////////
                    INVARIANT 9 — DIRECT ETH ALWAYS REJECTED
    //////////////////////////////////////////////////////////////*/

    /// @notice The receive() function must always revert.
    ///         If this ever passes, ETH could enter outside the accounting
    ///         system and break the solvency invariant.
    function invariant_directEthAlwaysReverts() public {
        vm.deal(address(this), 1 ether);
        (bool success,) = address(marketplace).call{value: 1 ether}("");
        assertFalse(success);
    }
}
