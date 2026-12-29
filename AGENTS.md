# Changing this repository

```bash
swift test
python3 break.py                # plants a fault at a time, and each has to be refused for its own reason
swift build -c release --product shop
python3 crash.py "$(swift build -c release --show-bin-path)/shop" /tmp/rows.db 20  # kills programs at random: is all that was said true?
```

- `Machine.swift` is what a machine is, `Shape.swift` reads its types from what Swift writes for `Codable`, `Prove.swift` tries
  every case, `Proved.swift` runs it and shows it, and `Rows.swift` is all the SQL and saves it.
- **A check is never lost.** What refuses less than before needs the reason in the commit, and a new check comes with a fault
  in `break.py`.
- The words of a move and the tables are the same as in
  [state-machine-ts-effect](https://github.com/turbotobias/state-machine-ts-effect), whose `alike/alike.py` compares Swift,
  TypeScript and Blood on random machines. Change them in all, or in none.
- It is public: no product's name, path, data or rule in code, tests, commits or issues.
- A release: raise the version in `README.md`, all of the above, build it for iOS and watchOS, commit, tag `X.Y.Z` (Swift's
  packages want no `v`), push both.
