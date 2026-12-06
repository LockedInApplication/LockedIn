# Native Discover Preferences Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Let iPhone users complete the same private matching, location confirmation, and distance settings as on web.

**Architecture:** Extend the authenticated LockedInKit discovery client and wire native SwiftUI editors into the existing Discover routes. Refresh profile eligibility and search results from the server after successful changes.

**Tech Stack:** SwiftUI, Core Location, LockedInKit, XCTest.

**Spec:** Approved Dec 6: web parity for matching, location, and distance; no photo management changes.

## Constraints and review focus

- Use the existing endpoints and server eligibility rules; never publish private settings.
- Never request location before an explicit tap. Retain an unexpired prior confirmation if refreshing fails.
- Match the web's 5, 10, 25, 50 mile choices and ability to remove the saved area.
- Cover changed birthdays, stale revisions, denied or inaccurate location, invalid lookup tokens, and sign-out during an operation.

## Tasks

- [ ] Private matching: Add request-contract tests for GET, revisioned PUT including birthday change confirmation, and DELETE on `/api/discovery/match-preferences`. Run red, implement the API and native editor, then run green. Replace matching web links in DiscoverView and DiscoveryBrowseView and verify first-time save advances to preview.
- [ ] Location confirmation: Test POST payload to `/api/discovery/location-check` and the 5,000 m accuracy boundary. Run red, implement the API and one-shot Core Location flow, then run green. Add the when-in-use permission description and test denied and failed refresh paths without clearing previously confirmed state.
- [ ] Distance preferences: Test lookup POST, token-based and range-only PUT, and DELETE under `/api/discovery/distance-preferences`. Run red, implement API methods and editor, then run green. Keep the current browsing mode until the server accepts a change, then refresh and verify city fallback after removal.
- [ ] Verify: Run the LockedInKit Swift test suite and a simulator Xcode build. Exercise the native setup path, settings edits, location permission states, and browse refresh where a test account/device is available. Report any untested device or production behavior separately.
