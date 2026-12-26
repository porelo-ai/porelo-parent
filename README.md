# porelo-parent

<img src="doc/images/crazy-chicken.svg" width="350" alt="Crazy chicken - just hatched">

> **Crazy chicken - just hatched.** Interfaces, formats and even the purpose may change any day. Use it only to try
> ideas, never to build on.

Porelo Parent POM

[Contributing](CONTRIBUTING.md), and [reporting a vulnerability](SECURITY.md).

Its own Maven build uses nothing of another Porelo repository. It pins the build tools `porelo-machines` and
`porelo-release` from `porelo-buildtools` (`porelo.buildtools.version`) for its children, and its workflows run them
through the profile `ci-tools`.

## Nullness

A module built on this parent has its main code checked by NullAway as a compile error, in every package under
`nullaway.annotated.packages` (default `org.fuin.porelo`), whether or not the package is marked `@NullMarked`: an
unmarked package is never skipped, so no repository needs a test of its own that every package is marked. A
repository whose code lies under another package names it in that property, since outside it only `@NullMarked`
packages are checked and nothing warns; `nullaway.args` takes further options. A library jar's class under those
packages counts as annotated too, so its unannotated returns are taken as non-null.

A line that narrows this is refused at `validate`, naming it: a `nullaway.args` that switches NullAway off or down
(`-Xep:NullAway:OFF`, `WARN`, `SUPPRESS`, `-XepOpt:NullAway:OnlyNullMarked=true`) or excludes paths, and a
`nullaway.annotated.packages` that is empty or not a comma-separated list of package names. A repository that must
narrow it sets `nullaway.narrowing.reason` to a non-empty text, which then stands in its pom as its visible, reviewable
choice. Java the build itself generates under `target/generated-sources` is not checked, by path, so a generator
upgrade cannot break a repository's compile; every hand-written package under `nullaway.annotated.packages`,
`@NullMarked` or not, is still checked.

Error Prone runs with every check off except NullAway and Finally, both errors: a `return`, `throw`, `break` or
`continue` that leaves a `finally` block fails the compile of main code, naming the file and line.

## ArchUnit

ArchUnit is managed here at one version, `archunit.version`, ahead of any imported BOM: a repository declares
`archunit` or `archunit-junit5` in test scope without a version and takes none from elsewhere.

## Dependency bans

Four bans keep a module from naming what it may reach only through an interface. Each is off until a repository
sets its property to `false`, and a module that is an exception sets it back to `true` in its own pom, so the
exceptions are a list of poms that only shrinks. A ban checks a module's own `<dependencies>`, never what they bring
along, nor its plugins' dependencies or imported boms.

| Property | A module may not name |
|---|---|
| `porelo.ban.forge-clients.skip` | `porelo-forge-client-*`: a forge is reached through its adapter |
| `porelo.ban.git-tree.skip` | `porelo-organization-git-tree`: only what composes the program declares it |
| `porelo.ban.core-from-tools.skip` | any Porelo artifact but `porelo-wire`, `porelo-wire-adapter`, `porelo-contracts-base`, `porelo-contracts-http`, `porelo-contracts-daemon`, `porelo-contracts-adapter`, `porelo-contracts-messaging`, `porelo-contracts-planner`, and `porelo-contracts-http-stand-in` in test scope |
| `porelo.ban.core-from-agents.skip` | any Porelo artifact but `porelo-agent-api`, `porelo-agent-support`, `porelo-agent-wire`, `porelo-wire`, `porelo-wire-adapter`, `porelo-contracts-base`, and `porelo-acceptance-kit` in test scope |

## The building machine's architecture

Three properties name the architecture of the machine a build runs on, so no repository keeps the values itself:

| Property | amd64 | aarch64 |
|---|---|---|
| `porelo.arch.deb` | `amd64` | `arm64` |
| `porelo.arch.rpm` | `x86_64` | `aarch64` |
| `porelo.native.march` | `x86-64` | `armv8-a` |

On another architecture they stay unset. This pom only names the values; the repository's own build puts them into
its `-march` argument, package names and control files.

## Publishing a snapshot

The Publish step deploys under the profile named by the forge's variable `PORELO_DEPLOY_PROFILE`, and refuses any
other value:

- **`central-sonatype-release`** (GitHub): signed, to Sonatype's snapshots.
- **`forge-release`** (a local Forgejo): unsigned, to the Maven registry at `MAVEN_SNAPSHOTS_URL`, as the user
  `porelo-publisher` with the token in `PORELO_PUBLISHER_TOKEN`. A release version is refused.

A module built on this parent deploys under either profile when it sets `skipPublishing` to `false`.

On a local forge whose organization is private, the registry refuses an anonymous reader (`401`), and an
organization member's token reads it.

## The acceptance run of an agent repository

The profile `acceptance` activates by itself only in a module that has `src/acceptance/java` and is given a non-empty
`porelo.acceptance.host`, both. So the ordinary build neither resolves the kit nor compiles `src/acceptance`, and
porelo, which runs a suite of its own under the same host property, is not given the kit. Naming the profile with
`-Pacceptance` turns it on without that check. It adds:

- `porelo-acceptance-kit` in test scope at `porelo.kit.version`, which the repository sets;
- the source and resource roots `src/acceptance/java` and `src/acceptance/resources`, in the build-helper execution
  `porelo-acceptance-sources`;
- the Failsafe execution `porelo-acceptance`. It passes the scenarios the host, `porelo.acceptance.user` (default
  `acceptance`), `porelo.acceptance.as`, `porelo.acceptance.key`, the feature root and the report plugins.

Both executions carry names of their own, so neither merges with an execution of the repository's own, and the
Failsafe settings hold for this execution alone.

`porelo.acceptance.key` has no default. It names the key's file, or the kit reads the key's text from the environment
variable `PORELO_ACCEPTANCE_KEY`; with neither the kit refuses to start. Never put the key's text into a Maven property,
not even through `${env.…}`: Failsafe writes every system property into its reports and its files for the fork.

A repository names its agent's values as Maven properties and repeats nothing else: `porelo.agent.name`, `.label`,
`.package`, `.provider`, `.refused-host`, `.declared-host`, `.bill.tree` and `.bill.cli`, each passed as the system
property of the same name, and `porelo.agent.tags`, passed as `cucumber.filter.tags`. A property left empty arrives as
an empty value, which the kit takes as unset and refuses, naming it, where a scenario needs it; an empty
`porelo.agent.tags` selects every scenario.
