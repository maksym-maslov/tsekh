# 3. Stock is an immutable ledger

**Status:** accepted, 1 January 2027

## Context

A food producer must know not only how much stock there is, but also which lot it came from, when it expires and where it went. If stock is one number that people edit, a wrong number cannot be explained: the old value is gone, and so is the reason.

## Decision

Every change of stock is a new `StockMovement` row with a lot, a location, a signed quantity, a kind and a reason. Movements are never edited or deleted. A mistake is fixed with a `correction` movement that points to the wrong one.

The current stock is the sum of the movements. `StockBalance` keeps that sum ready to read and is updated in the same transaction. The database itself checks that `on_hand` is not negative and that `reserved` stays between 0 and `on_hand`. A nightly job recalculates every balance and raises an alert if one differs.

## Alternatives

- **An editable quantity on the product or lot.** The simplest to build and the fastest to read. But it has no history, and two people can overwrite each other's change.
- **A ledger without cached balances.** There is nothing to keep in sync. But each stock page would sum the whole history, and there would be no row to lock while an order reserves stock.
- **Full event sourcing.** Every table would be rebuilt from events. That is much more work, and only stock needs this kind of history.

## Consequences

- Any balance can be explained line by line, and a lot can be traced from its receipt to the order it left with.
- FEFO reservation locks the balance rows, so two orders cannot reserve the same stock.
- The movements table only grows. At this size that is not a problem for years.
- The cached balance is a second copy of the truth, so it needs the nightly check.
- Users cannot simply fix a number. The UI has to make corrections easy.
