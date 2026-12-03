# Demo

The script below writes `before-after.txt` here, the recording behind the README demo. Run it to build or rebuild it:

```
plugins/no-zombies/tests/demo.sh
```

The script runs the Leak fixture (`plugins/no-zombies/tests/fixtures/leak.sh`) twice, once bare and once through `nz run`, next to a Decoy it starts itself. It needs a working `ps`, touches only processes it started, and cleans up after itself.
