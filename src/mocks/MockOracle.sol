// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract MockOracle {
    uint256 public price = 2000e8; // $2000 with 8 decimals
    
    event PriceUpdated(uint256 newPrice);
    
    function getPrice() external view returns (uint256) {
        return price;
    }
    
    function setPrice(uint256 _price) external {
        price = _price;
        emit PriceUpdated(_price);
    }
}