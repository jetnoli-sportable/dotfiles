# Shelf labels - Plan

## Product Contract

### Key Decisions

- Labels share one queue. The open question about reprints is decision D1 in verify.json.

### Requirements

- R1. A librarian can print a spine label for a book from its record page. (DD1)
- R2. Labels print in the order they were asked for, and a book never gets two
  labels from one request. (DD1, DI1)
- R3. The label fits the printer's label size without settings. (DD2; see D1)
- R4. A printer that reports no size is refused with a message. (DA1)

### Plan changes

(none yet)

## Implementation Units

### U1. Label printer and its queue

**Requirements:** R1, R2

### U2. Size check

**Requirements:** R4
