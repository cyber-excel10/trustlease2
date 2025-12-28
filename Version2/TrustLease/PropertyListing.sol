// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

interface ILandlordRegistry {
    function isVerifiedLandlord(address _landlordAddress) external view returns (bool);
    function incrementListingCount(address _landlordAddress) external;
}

/**
 * @title PropertyListing
 * @dev Manages rental property listings
 * @notice Only verified landlords can create property listings
*/

contract PropertyListing is Ownable, ReentrancyGuard {
    struct Property {
        uint256 propertyId;
        address landlord;
        uint256 rentAmount;
        uint256 securityDeposit;
        uint256 leaseDuration;
        string   propertyDetails;
        bool isActive;
        bool hasActiveTenant;
        uint256 createdAt;
    }

    ILandlordRegistry public landlordRegistry;
    uint256 public propertyCounter;
    address public rentalAgreementContract;

    mapping(uint256 => Property) public properties;
    mapping(address => uint256[]) public landlordProperties;

     event PropertyListed(
        uint256 indexed propertyId,
        address indexed landlord,
        uint256 rentAmount,
        uint256 securityDeposit,
        uint256 leaseDuration,
        uint256 timestamp
    );
    
    event PropertyDeactivated(
        uint256 indexed propertyId,
        address indexed landlord,
        uint256 timestamp
    );
    
    event PropertyReactivated(
        uint256 indexed propertyId,
        address indexed landlord,
        uint256 timestamp
    );
    
    event TenantStatusUpdated(
        uint256 indexed propertyId,
        bool hasActiveTenant
    );

    event RentalAgreementContractSet(address newAddress);
    
    /**
     * @dev Constructor sets the LandlordRegistry contract address
     * @param _landlordRegistry Address of the LandlordRegistry contract
    */
    constructor(address _landlordRegistry) Ownable(msg.sender) {
        require(_landlordRegistry != address(0), "Invalid registry address");
        landlordRegistry = ILandlordRegistry(_landlordRegistry);
        propertyCounter = 0;
    }

    modifier onlyRentalAgreement() {
    require(msg.sender == rentalAgreementContract, "Only RentalAgreement can call");
    _;
}
    
    /**
     * @notice Create a new property listing
     * @param _rentAmount Monthly rent amount in Wei
     * @param _securityDeposit Security deposit amount in Wei
     * @param _leaseDuration Lease duration in seconds
     * @param _propertyDetails Property details (IPFS hash)
     */
    function listProperty(
        uint256 _rentAmount,
        uint256 _securityDeposit,
        uint256 _leaseDuration,
        string calldata _propertyDetails
    ) external nonReentrant returns (uint256) {
        require(
            landlordRegistry.isVerifiedLandlord(msg.sender),
            "Only verified landlords can list properties"
        );
        require(_rentAmount > 0, "Rent amount must be greater than 0");
        require(_securityDeposit > 0, "Security deposit must be greater than 0");
        require(_leaseDuration > 0, "Lease duration must be greater than 0");
        require(bytes(_propertyDetails).length > 0, "Property details cannot be empty");
        
        uint256 newPropertyId = propertyCounter++;
        
        properties[newPropertyId] = Property({
            propertyId: newPropertyId,
            landlord: msg.sender,
            rentAmount: _rentAmount,
            securityDeposit: _securityDeposit,
            leaseDuration: _leaseDuration,
            propertyDetails: _propertyDetails,
            isActive: true,
            hasActiveTenant: false,
            createdAt: block.timestamp
        });
        
        landlordProperties[msg.sender].push(newPropertyId);
        landlordRegistry.incrementListingCount(msg.sender);
        
        emit PropertyListed(
            newPropertyId,
            msg.sender,
            _rentAmount,
            _securityDeposit,
            _leaseDuration,
            block.timestamp
        );
        
        return newPropertyId;
    }
    
    /**
     * @notice Deactivate a property listing
     * @param _propertyId ID of the property to deactivate
    */
    function deactivateProperty(uint256 _propertyId) external {
        Property storage property = properties[_propertyId];
        
        require(property.landlord == msg.sender, "Only landlord can deactivate");
        require(property.isActive, "Property already inactive");
        require(!property.hasActiveTenant, "Cannot deactivate with active tenant");
        
        property.isActive = false;
        
        emit PropertyDeactivated(_propertyId, msg.sender, block.timestamp);
    }
    
    /**
     * @notice Reactivate a property listing
     * @param _propertyId ID of the property to reactivate
     */
    function reactivateProperty(uint256 _propertyId) external {
        Property storage property = properties[_propertyId];
        
        require(property.landlord == msg.sender, "Only landlord can reactivate");
        require(!property.isActive, "Property already active");
        require(!property.hasActiveTenant, "Property has active tenant");
        
        property.isActive = true;
        
        emit PropertyReactivated(_propertyId, msg.sender, block.timestamp);
    }

    function setRentalAgreementContract(address _newAddress) external onlyOwner {
    require(_newAddress != address(0), "Invalid address");
    rentalAgreementContract = _newAddress;
    emit RentalAgreementContractSet(_newAddress);
}
    
    /**
     * @notice Update tenant status (called by RentalAgreement contract)
     * @param _propertyId ID of the property
     * @param _hasActiveTenant Whether property has an active tenant
     */
    function updateTenantStatus(uint256 _propertyId, bool _hasActiveTenant) external onlyRentalAgreement {
        Property storage property = properties[_propertyId];
        require(property.propertyId == _propertyId, "Property does not exist");
        
        property.hasActiveTenant = _hasActiveTenant;
        
        emit TenantStatusUpdated(_propertyId, _hasActiveTenant);
    }
    
/**
 * @notice Get property details
 * @param _propertyId ID of the property to query
 * @return propertyId Unique identifier of the property
 * @return landlord Address of the property owner/landlord
 * @return rentAmount Monthly rent amount in wei
 * @return securityDeposit Security deposit amount in wei
 * @return leaseDuration Lease duration in seconds
 * @return propertyDetails String containing property description (usually IPFS hash)
 * @return isActive Whether the listing is currently active
 * @return hasActiveTenant Whether the property has a current tenant
 * @return createdAt Timestamp when the property was listed
 */

    function getProperty(uint256 _propertyId) 
        external 
        view 
        returns (
            uint256 propertyId,
            address landlord,
            uint256 rentAmount,
            uint256 securityDeposit,
            uint256 leaseDuration,
            string memory propertyDetails,
            bool isActive,
            bool hasActiveTenant,
            uint256 createdAt
        ) 
    {
        Property memory property = properties[_propertyId];
        return (
            property.propertyId,
            property.landlord,
            property.rentAmount,
            property.securityDeposit,
            property.leaseDuration,
            property.propertyDetails,
            property.isActive,
            property.hasActiveTenant,
            property.createdAt
        );
    }
    
    /**
     * @notice Get all property IDs for a landlord
     * @param _landlord Address of the landlord
     * @return Array of property IDs
     */
    function getLandlordProperties(address _landlord) 
        external 
        view 
        returns (uint256[] memory) 
    {
        return landlordProperties[_landlord];
    }
    
    /**
     * @notice Check if property is available for rent
     * @param _propertyId ID of the property
     * @return bool True if available
     */
    function isPropertyAvailable(uint256 _propertyId) external view returns (bool) {
        Property memory property = properties[_propertyId];
        return property.isActive && !property.hasActiveTenant;
    }
    
    /**
     * @notice Get total number of properties listed
     * @return uint256 Total property count
     */
    function getTotalProperties() external view returns (uint256) {
        return propertyCounter;
    }
}