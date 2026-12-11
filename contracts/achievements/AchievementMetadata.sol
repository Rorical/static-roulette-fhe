// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @title Achievement cassette metadata
/// @author Static Roulette contributors
/// @notice Encodes a cassette label and its metadata as nested data URIs.
library AchievementMetadata {
    // JSON and SVG attributes use double quotes inside the Solidity literals.
    // solhint-disable quotes, gas-small-strings
    /// @notice Render a previously issued achievement from its fixed catalog entry and mint time.
    /// @param title The achievement title.
    /// @param rarity The catalog rarity.
    /// @param claimedAt The mint time in Unix seconds.
    /// @return The ERC-721 metadata URI.
    function uri(string memory title, string memory rarity, uint64 claimedAt) internal pure returns (string memory) {
        string memory artwork = _label(title, rarity, _date(claimedAt));
        bytes memory json = abi.encodePacked(
            '{"name":"',
            title,
            '","image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(artwork)),
            '","attributes":[{"trait_type":"Rarity","value":"',
            rarity,
            '"},{"display_type":"date","trait_type":"Claimed","value":',
            Strings.toString(claimedAt),
            "}]}"
        );
        return string.concat("data:application/json;base64,", Base64.encode(json));
    }

    function _label(
        string memory title,
        string memory rarity,
        string memory date
    ) private pure returns (string memory) {
        return
            string.concat(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 194">',
                '<rect width="320" height="194" rx="16" fill="#0a0806"/>',
                '<rect x="14" y="14" width="292" height="148" rx="8" fill="#e9e4da"/>',
                '<path d="M14 43h292v4H14z" fill="#ff8c1a"/>',
                '<g fill="#0a0806" font-family="monospace">',
                '<text x="28" y="36" font-size="12">',
                rarity,
                '</text><text x="28" y="80" font-size="23" font-weight="bold">',
                title,
                '</text><text x="28" y="149" font-size="12">',
                date,
                "</text></g>",
                '<rect x="61" y="94" width="198" height="35" rx="17" fill="#0a0806"/>',
                '<path d="M95 111h130" stroke="#ff8c1a" stroke-width="4"/>',
                '<g fill="#fff6e6"><circle cx="85" cy="111" r="10"/><circle cx="235" cy="111" r="10"/></g>',
                '<path d="M102 169h116l12 25H90z" fill="#ff8c1a"/></svg>'
            );
    }

    function _date(uint64 timestamp) private pure returns (string memory) {
        // Shift the calendar origin to March so leap days end each Gregorian year.
        uint256 day = uint256(timestamp) / 1 days + 719468;
        uint256 era = day / 146097;
        uint256 dayOfEra = day % 146097;
        uint256 yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365;
        uint256 year = yearOfEra + era * 400;
        uint256 dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100);
        uint256 monthFromMarch = (5 * dayOfYear + 2) / 153;
        uint256 dayOfMonth = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1;
        uint256 month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9;
        if (month <= 2) ++year;
        return string.concat(Strings.toString(year), "-", _twoDigits(month), "-", _twoDigits(dayOfMonth));
    }

    function _twoDigits(uint256 number) private pure returns (string memory) {
        return string.concat(number < 10 ? "0" : "", Strings.toString(number));
    }
}
