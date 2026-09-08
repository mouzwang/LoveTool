# iCost 记账功能对齐 QA

- Source visual truth: `/Users/yusir/Documents/Codex/2026-08-30/ni/work/icost-ledger-audit-20260902/02-add-expense.png`, `/Users/yusir/Documents/Codex/2026-08-30/ni/work/icost-ledger-audit-20260902/09-discount.png`, `/Users/yusir/Documents/Codex/2026-08-30/ni/work/icost-ledger-audit-20260902/10-tags.png`
- Implementation screenshots: `/tmp/icost-qa-latest/DFE85EF9-86BA-426A-AB32-7FFF5658FA3E.png`, `/tmp/icost-qa-latest/85FFB3F4-DC2D-413F-ACD4-A5285007A3C8.png`
- Viewport: iPhone 12 Pro Max, iOS 18 simulator, portrait, light appearance
- State: new expense editor and discount editor with amount entered

## Full-view comparison evidence

The implementation follows the same information hierarchy as iCost: modal editor, centered expense/income/transfer segmented control, five-column category grid, selected red category, child-category ellipsis badge, horizontal action strip, amount card, and four-column calculator. The discount editor uses an in-sheet amount field and calculator rather than the system keyboard.

## Focused comparison evidence

- Category region: the selected category is red; unselected categories remain gray; only the category with children displays an ellipsis badge. Choosing `三餐` leaves the parent icon selected while showing the selected child name.
- Action strip: account, reimbursement, discount, image, and tags use compact white chips in the same order as the reference.
- Discount sheet: dimmed editor behind a bottom sheet, centered title, close and done controls, amount field, arithmetic keys, delete key, and yellow completion action.
- Typography: system Chinese type, hierarchy and numeric emphasis are consistent; exact iCost custom icon stroke shapes are not available and SF Symbols are the intentional native substitute.
- Colors: expense coral, neutral gray category states, blue navigation actions, orange image action, teal tag action, and yellow discount completion state map to the reference.
- Image quality: no placeholder or emoji assets are used; system vector icons remain sharp. User-selected photos are persisted as JPEG and displayed with aspect fill.
- Copy: category, reimbursement, discount, image, tag, setting, save-again, and completion labels match the observed product language.

## Findings

No actionable P0/P1/P2 mismatch remains in the scoped states. The implementation has fewer default categories in an empty test database than the user's migrated production database; this is expected test-fixture content, not a production UI defect.

## Patches made

- Added parent/child category selection and correct ellipsis/selection semantics.
- Added reimbursement, discount, transfer fee, image, and tag editors with persistent edit/detail round-trip.
- Replaced system decimal keyboard in discount/fee with the matching in-sheet calculator.
- Added linked refunds, category create/edit/reorder/archive, attachment cleanup, and per-entry metadata files.
- Added regression coverage for child category, discount, tag persistence, and transfer-fee balances.

## Verification

- Simulator build passed.
- Full unit and UI suite passed: 14/14 tests.

final result: passed
