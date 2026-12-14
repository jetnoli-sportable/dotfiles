# Shelf labels - design record

## Decisions

- DD1. Labels are printed from one queue, oldest first, so a reprint never jumps ahead.
- DD2. The label size is read from the printer, not configured. (asked)

## Invariants

- DI1. A label is never printed twice for one book.

## Assumptions

- DA1. Every shelf printer reports its label size.

## Vocabulary

- **Label**: the sticker on a book's spine with its shelf code.
- **Queue**: labels waiting for the printer, oldest first.

## Research

- Most library systems print spine labels in batches; one queue matches that (catalogue vendor notes).
