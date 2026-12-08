# Check-in Topic Cards Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to implement the plan. Steps use checkboxes.

**Goal:** Make the partner invitation, topic library, and choice preview match the approved web mockup.

**Architecture:** Keep `ConversationLibrary` in charge of the local preview and existing topic state. Render a topic or a flexible-choice confirmation in `ConversationTopicPreview`, and submit only on its explicit button. Use existing catalog keys to display a public sample question and style each card.

**Tech Stack:** React, TypeScript, Sass modules, Vitest.

**Spec:** `docs/superpowers/specs/2026-12-07-check-in-topic-cards-design.md`.

## Review focus

Test partner match vs alternate choice, the null payload for flexible choice, read-only preview while a check-in is active, one notification anchor, and live partner-choice changes while preview is open. Preserve focus on Back and Escape, using the library heading when the original card disappears.

## Task 1: Ship the featured invitation, topic cards, and preview

- [x] Add failing component tests for the featured preview CTA, accessible choice anchor, sample question, match and alternate labels, blocked submission, and explicit flexible confirmation.
- [x] Implement the editorial grid and preview using the existing `onStart(packKey: string | null)` boundary. No API changes or simulated result screen.
- [x] Run the web suite, TypeScript and scoped lint.

The examples are public catalog questions. Layout and keyboard focus logic were reviewed in source; a live two-account browser check was not run.
