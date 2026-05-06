// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title NFT Marketplace
/// @author FSTO
/// @notice A simple marketplace to list, buy, cancel, and update NFTs
/// @dev Uses ETH for payments and assumes trusted ERC721 contracts
contract NftMarketplace is ReentrancyGuard {
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/
    /// @notice Caller is not the owner of the specified token.
    error NftMarketplace__InvalidOwner();

    /// @notice Token is already listed; cannot list again without cancelling first.
    error NftMarketplace__NftAlreadyListed();

    /// @notice Listing price must be greater than zero.
    error NftMarketplace__PriceCanNotBeZero();

    /// @notice Marketplace is not approved to transfer this token.
    error NftMarketplace__NotApprovedForMarketplace();

    /// @notice Token has no active listing.
    error NftMarketplace__NftNotListed();

    /// @notice Seller cannot purchase their own listing.
    error NftMarketplace__SelfBuyNotAllowed();

    /// @notice msg.value is not equal to the listing price.
    error NftMarketplace__IncorrectPrice();

    /// @notice A low-level ETH transfer failed.
    error NftMarketplace__TransferFailed();

    /// @notice Caller has no proceeds to withdraw.
    error NftMarketplace__NoProceeds();

    /// @notice Caller is not the listing's original seller.
    error NftMarketplace__NotSeller();

    /// @notice Can't send direct ETH
    error NftMarketplace__DirectEthNotAllowed();

    /*//////////////////////////////////////////////////////////////
                                 TYPES
    //////////////////////////////////////////////////////////////*/

    /// @notice Represents an NFT listing
    /// @param price Price in wei
    /// @param seller Address of seller
    struct Listing {
        uint256 price;
        address seller;
    }

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    /// @notice Mapping of NFT contract => tokenId => Listing
    mapping(address nftContract => mapping(uint256 tokenId => Listing)) public listings;

    /// @notice seller => amount earned
    mapping(address seller => uint256 amount) public proceeds;

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    /// @notice Emitted when NFT is listed
    event NftListed(address indexed seller, address indexed nftContract, uint256 indexed tokenId, uint256 price);

    /// @notice Emitted when NFT is bought
    event NftBought(address indexed buyer, address indexed nftContract, uint256 indexed tokenId, uint256 price);

    /// @notice Emitted when listing is canceled
    event ListingCanceled(address indexed seller, address indexed nftContract, uint256 indexed tokenId);

    /// @notice Emitted when price is updated
    event ListingPriceUpdated(
        address indexed seller, address indexed nftContract, uint256 indexed tokenId, uint256 price
    );

    /*//////////////////////////////////////////////////////////////
                                 MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /// @dev Reverts if the token already has an active listing.
    ///      Used by listNFT to prevent duplicate listings.
    modifier notListed(address nft, uint256 tokenId) {
        if (listings[nft][tokenId].seller != address(0)) revert NftMarketplace__NftAlreadyListed();
        _;
    }

    /// @dev Reverts if the token does NOT have an active listing.
    ///      Used by buy, cancel, and update to ensure the listing exists.
    modifier isListed(address nft, uint256 tokenId) {
        if (listings[nft][tokenId].seller == address(0)) revert NftMarketplace__NftNotListed();
        _;
    }

    /// @dev Reverts if msg.sender is not the seller on record for this listing.
    modifier onlySeller(address nft, uint256 tokenId) {
        if (listings[nft][tokenId].seller != msg.sender) revert NftMarketplace__NotSeller();
        _;
    }

    /// @dev Reverts if `spender` is not the current ERC-721 owner of the token.
    modifier onlyTokenOwner(address nft, uint256 tokenId) {
        if (IERC721(nft).ownerOf(tokenId) != msg.sender) revert NftMarketplace__InvalidOwner();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                                EXTERNAL
    //////////////////////////////////////////////////////////////*/

    /// @notice List an NFT for sale
    /// @param nft Address of ERC721 contract
    /// @param tokenId Token ID to list
    /// @param price Sale price in wei
    function listNFT(address nft, uint256 tokenId, uint256 price)
        external
        notListed(nft, tokenId)
        onlyTokenOwner(nft, tokenId)
    {
        if (price == 0) revert NftMarketplace__PriceCanNotBeZero();

        IERC721 nftToken = IERC721(nft);

        // Check approval
        address approvedAddress = nftToken.getApproved(tokenId);
        bool operatorApproval = nftToken.isApprovedForAll(msg.sender, address(this));

        if (approvedAddress != address(this) && !operatorApproval) {
            revert NftMarketplace__NotApprovedForMarketplace();
        }

        listings[nft][tokenId] = Listing(price, msg.sender);

        emit NftListed(msg.sender, nft, tokenId, price);
    }

    /// @notice Buy a listed NFT
    /// @param nft Address of ERC721 contract
    /// @param tokenId Token ID to purchase
    function buyNFT(address nft, uint256 tokenId) external payable nonReentrant isListed(nft, tokenId) {
        Listing memory listing = listings[nft][tokenId];

        if (msg.sender == listing.seller) revert NftMarketplace__SelfBuyNotAllowed();
        if (msg.value != listing.price) revert NftMarketplace__IncorrectPrice();

        IERC721 nftToken = IERC721(nft);

        // Ensure seller still owns NFT
        if (nftToken.ownerOf(tokenId) != listing.seller) {
            // delete the stale listing
            delete listings[nft][tokenId];
            revert NftMarketplace__InvalidOwner();
        }

        // Check approval
        if (nftToken.getApproved(tokenId) != address(this) && !nftToken.isApprovedForAll(listing.seller, address(this)))
        {
            revert NftMarketplace__NotApprovedForMarketplace();
        }

        // Effects
        delete listings[nft][tokenId];
        proceeds[listing.seller] += listing.price;

        // Interaction
        nftToken.safeTransferFrom(listing.seller, msg.sender, tokenId);

        emit NftBought(msg.sender, nft, tokenId, listing.price);
    }

    /// @notice Withdraw earnings
    function withdrawProceeds() external nonReentrant {
        uint256 amount = proceeds[msg.sender];
        if (amount == 0) revert NftMarketplace__NoProceeds();

        proceeds[msg.sender] = 0;

        (bool success,) = msg.sender.call{value: amount}("");
        if (!success) revert NftMarketplace__TransferFailed();
    }

    /// @notice Cancel an active listing
    /// @param nft Address of ERC721 contract
    /// @param tokenId Token ID to cancel
    function cancelListing(address nft, uint256 tokenId) external isListed(nft, tokenId) onlySeller(nft, tokenId) {
        delete listings[nft][tokenId];

        emit ListingCanceled(msg.sender, nft, tokenId);
    }

    /// @notice Update price of an existing listing
    /// @param nft Address of ERC721 contract
    /// @param tokenId Token ID to update
    /// @param newPrice set new price
    function updateListingPrice(address nft, uint256 tokenId, uint256 newPrice)
        external
        isListed(nft, tokenId)
        onlySeller(nft, tokenId)
        onlyTokenOwner(nft, tokenId)
    {
        if (newPrice == 0) revert NftMarketplace__PriceCanNotBeZero();

        listings[nft][tokenId].price = newPrice;

        emit ListingPriceUpdated(msg.sender, nft, tokenId, newPrice);
    }

    /*//////////////////////////////////////////////////////////////
                                FALLBACK
    //////////////////////////////////////////////////////////////*/

    /// @notice Reject unexpected ETH sent directly to the contract.
    ///         All ETH should enter via buyNFT.
    receive() external payable {
        revert NftMarketplace__DirectEthNotAllowed();
    }
}
