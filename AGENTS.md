# Local instructions

`keyboard` is our fork of HeliBoard, an Android keyboard. Our own line is the `beta` branch, based on upstream's latest stable release; `main` stays upstream's, untouched. Part of the `keyboard` Project.

## Domain docs

No CONTEXT.md yet: `/domain-modeling` writes it when a term needs pinning down.

## Rules

- **Branches**: cut every branch from `beta` and open its pull request against `beta`. Never commit to `main` or open a pull request against it: it stays upstream's.
- **Issues**: on this repository, never on upstream HeliBoard.
