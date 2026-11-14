Checks are selected through `.ci/ccid.toml` and run by the pinned shared ccid runner on a trusted worker.

The default selection is `eval,native`. Native Linux success does not certify a foreign architecture, a separately selected image or hardware gate, or publication. Use `list` to inspect available native Nix checks, and select existing results or affected checks before scheduling more work.

CI runs on Forgejo own compute (label `linux`) through the `verify` job, by manual dispatch. ARM is never emulated: `eval` evaluates every declared system, including `aarch64-linux`, without building it. Nothing runs on the GitHub or GitLab copies.
