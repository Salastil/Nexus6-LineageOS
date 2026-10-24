# Local patches

Applied by `./nexus6 sync` (scripts/apply-patches.sh) after every sync:

```
patches/<lineage-branch>/<project path>/NNNN-description.patch
e.g. patches/lineage-23.2/device/moto/shamu/0001-shamu-fix-build.patch
```

Create them with `git format-patch m/<lineage-branch>` inside the project.
See [docs/PORTING.md](../docs/PORTING.md).
