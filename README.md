# porelo-parent

<img src="doc/images/crazy-chicken.svg" width="350" alt="Crazy chicken - just hatched">

> **Crazy chicken - just hatched.** Interfaces, formats and even the purpose may change any day. Use it only to try
> ideas, never to build on.

Porelo Parent POM

[Contributing](CONTRIBUTING.md), and [reporting a vulnerability](SECURITY.md).

## Nullness

A module built on this parent has its main code checked by NullAway as a compile error, in every package under
`nullaway.annotated.packages` (default `org.fuin.porelo`), whether or not the package is marked `@NullMarked`: an
unmarked package is never skipped, so no repository needs a test of its own that every package is marked. A
repository whose code lies under another package names it in that property, since outside it only `@NullMarked`
packages are checked and nothing warns; `nullaway.args` takes further options. A library jar's class under those
packages counts as annotated too, so its unannotated returns are taken as non-null.

## Dependency bans

Five bans keep a module from naming what it may reach only through an interface. Each is off until a repository
sets its property to `false`, and a module that is an exception sets it back to `true` in its own pom, so the
exceptions are a list of poms that only shrinks. A ban checks a module's own `<dependencies>`, never what they bring
along, nor its plugins' dependencies or imported boms.

| Property | A module may not name |
|---|---|
| `porelo.ban.forge-clients.skip` | `porelo-forge-client-*`: a forge is reached through its adapter |
| `porelo.ban.git-tree.skip` | `porelo-organization-git-tree`: only what composes the program declares it |
| `porelo.ban.planner-github-store.skip` | `porelo-planner-store-github`: reached through the store interface |
| `porelo.ban.core-from-tools.skip` | any Porelo artifact but `porelo-wire` |
| `porelo.ban.core-from-agents.skip` | any Porelo artifact but `porelo-agent-api`, `porelo-wire`, and `porelo-acceptance-kit` in test scope |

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

The profile `acceptance` is active when `porelo.acceptance.host` is set, and not otherwise, so the ordinary build
neither resolves the kit nor compiles `src/acceptance`. It adds `porelo-acceptance-kit` in test scope at
`porelo.kit.version` (the repository sets it), the source and resource roots `src/acceptance/java` and
`src/acceptance/resources`, and a Failsafe run that passes the host, `porelo.acceptance.user` (default `acceptance`),
`porelo.acceptance.as`, `porelo.acceptance.key` (no default: the key's file, or its text in the environment variable `PORELO_ACCEPTANCE_KEY`; with neither the kit refuses to start), the feature root and the report
plugins to the scenarios.

A repository names its agent's values as Maven properties and repeats nothing else: `porelo.agent.name`, `.label`,
`.package`, `.provider`, `.refused-host`, `.declared-host`, `.bill.tree` and `.bill.cli`, each passed as the system
property of the same name, and `porelo.agent.tags`, passed as `cucumber.filter.tags`. A property left empty arrives as an empty value, which the kit
takes as unset and refuses naming it where a scenario needs it; an empty `porelo.agent.tags` selects every scenario.
