# octopus-demo: Photo Drop

This is just a quick demo. I wanted a no-frills way to show CI/CD with **GitHub Actions + Octopus Deploy + S3**,
so I built a tiny static photo gallery. I change a line of code, push, and watch it roll through the environments.

```mermaid
flowchart LR
    subgraph CI["① CI · GitHub Actions"]
        direction TB
        push(["💻 git push"]) --> build["📦 Build + zip<br/>photodrop.1.0.N"]
    end

    subgraph CD["② CD · Octopus Deploy"]
        direction LR
        dev["Development"] -- promote --> stg["Staging"] -- promote --> gate{{"✋ Approve"}} --> prod["Production"]
    end

    subgraph AWS["③ AWS S3 · octopus-photo-app"]
        direction TB
        s3d[("/development/")]
        s3s[("/staging/")]
        s3p[("/production/")]
    end

    build -- "same package, built once" --> dev
    dev --> s3d
    stg --> s3s
    prod --> s3p

    classDef devC fill:#dbeafe,stroke:#3b82f6,color:#1e3a8a
    classDef stgC fill:#fef3c7,stroke:#f59e0b,color:#78350f
    classDef prodC fill:#dcfce7,stroke:#22c55e,color:#14532d
    classDef gateC fill:#fee2e2,stroke:#ef4444,color:#7f1d1d
    classDef ciC fill:#f3f4f6,stroke:#6b7280,color:#111827
    class dev,s3d devC
    class stg,s3s stgC
    class prod,s3p prodC
    class gate gateC
    class push,build ciC
    style CI fill:#fafafa,stroke:#d1d5db
    style CD fill:#f5f3ff,stroke:#8b5cf6
    style AWS fill:#fff7ed,stroke:#fb923c
```

## What it deploys to

One S3 bucket with static website hosting, one folder per environment: `/development/`, `/staging/` and `/production/`.
Each site has a coloured banner with the environment (blue, amber, green) and the build number,
so I can tell at a glance which version is where.

<!-- Screenshot placeholder: the three environments side by side -->
<!-- ![Development, Staging and Production](docs/environments.png) -->

## How it works

GitHub builds it once. Octopus takes that same package and promotes it through the environments.
Nothing gets rebuilt along the way, so what I checked in Staging is exactly what lands in Production.

- **GitHub Actions** builds the site, zips it as `photodrop.1.0.<run>`, pushes it to Octopus, creates a release and deploys it to Development.
- **Octopus** handles everything after that: promoting, approving, and rolling back if I need to.
- **No secrets in the repo.** It's public. The Octopus API key is a GitHub secret and the AWS key lives in Octopus.

## The Octopus setup

Here's how Octopus is set up.

- **Project `OctoDemo`, version controlled.** The deployment process lives in [`.octopus/`](.octopus/) in this repo.
  When I save a change in the Octopus UI, Octopus commits it here. So the pipeline has history and diffs, same as the code.
- **Lifecycle: Development → Staging → Production.** Octopus won't let a release skip ahead. It has to go through Staging first.
- **Two steps:**
  1. **Approve production.** A Manual Intervention step scoped to Production only. Dev and Staging deploy hands-off, Production waits for me.
  2. **Upload a package to an AWS S3 bucket.** It drops the files into the bucket with the prefix `#{Octopus.Environment.Name | ToLower}/`.
     One step serves every environment, no copies.
- **Project variables.** `AWS.Account` points at the AWS account in Octopus, so no keys sit in the process or the repo.
- **Built-in package feed.** CI pushes each `photodrop` package straight to Octopus's own feed. No separate artifact repo needed.
- **Releases.** Octopus picks the release number and each release pins the package version plus the process at that commit.
  That's why rollback is just redeploying the previous release.

## What a change looks like

1. I change `title` or `themeColor` in [`site/config.js`](site/config.js) and push to `main`.
2. GitHub Actions builds the package, and Octopus deploys it to Development on its own.
3. I promote the same release to Staging, then to Production, where it sits until I approve it.
4. All three sites now show the new look and the same build number.
5. If I don't like it, I redeploy the previous release to Production. The old look is back in seconds, no code change.

## App modernization

Modernizing is rarely a big bang. For a while you're running the old app on VMs and the new pieces in containers, side by side. That's where having one deploy tool helps:

- **Old and new, same process.** Octopus deploys to [IIS, Windows services, Java app servers like Tomcat, Linux boxes over SSH](https://octopus.com/docs/deployments), and also to Kubernetes, ECS and Azure App Service. Same lifecycle, same approvals, same dashboard.
- **Move one target at a time.** Switching a component from a VM to a container means changing its step, not rebuilding the pipeline. The rest of the release doesn't care.
- **Side-by-side cutovers.** One release can deploy the legacy app and its replacement together, so you can shift traffic over gradually and roll back both if something breaks.
- **Config comes out of the scripts.** Connection strings and settings that used to be hard-coded in deploy scripts become [scoped variables](https://octopus.com/docs/projects/variables), which makes the new platform easier to stand up and the old one easier to retire.
- **The audit trail doesn't break mid-migration.** Who deployed what, where, and who approved it stays in one place, whether it landed on a 2012 Windows server or a Kubernetes cluster.

## Where this pattern goes next

A static site on S3 is a simple case. The same setup is useful in messier situations like these:

**The Jenkins pipeline that keeps growing.**
It started as build and deploy. Now there's a stage per environment, env vars hard-coded for each one and copy-pasted into a dozen jobs,
and every new setting means editing all of them. Let Jenkins just build and hand off the package. Octopus owns the deploy,
and settings become [variables scoped](https://octopus.com/docs/projects/variables) to an environment.
That's also the first step in modernizing the app: once the deploy isn't buried in Jenkins, moving it from a VM to a container is a step change in Octopus, not a pipeline rewrite.

**Backend and frontend on different tools.**
Say the backend team is on GitLab with Jenkins and the frontend team is on GitHub Actions. Each CI just builds its own package and hands it off,
either to Octopus's built-in feed or through an [external feed](https://octopus.com/docs/packaging-applications/package-repositories) like Docker, Maven or GitHub.
One Octopus release pins the versions of both, so they go out together and roll back together, no matter where the code lives.
Same goes if the backend is still a Windows service while the new frontend runs in containers: one release, two very different targets.

**QA needs automated tests before anything moves on.**
Add a QA environment to the lifecycle and a step after the deploy that runs the test suite against it (a script step running Playwright, Postman, whatever the team uses).
If the tests fail, the deployment fails, and the lifecycle won't let that release be promoted until a deployment to QA succeeds.
The test report can be saved as an [artifact](https://octopus.com/docs/projects/deployment-process/artifacts) on the deployment, so it's clear why a release got stuck.

**Shadow CI/CD.**
A team gets tired of waiting, so they stand up their own runner or a "temporary" EC2 instance with a cloud key pasted into it. Nobody else knows it's there.
That's more attack surface, credentials nobody rotates, a bill nobody's watching, and a gap when the auditors ask who deployed what.
Octopus doesn't stop someone with console access, but it makes the official path the easy one:
- Cloud credentials live in Octopus [accounts](https://octopus.com/docs/infrastructure/accounts), not in every team's pipeline, so teams don't need their own keys to ship.
- [Teams and roles](https://octopus.com/docs/security/users-and-teams/default-permissions) control who can deploy where, and Production still needs an approval.
- People sign in with the company's [SSO](https://octopus.com/docs/security/authentication) (Entra ID, Okta, Google Workspace or any OIDC provider), and with most of those, IdP groups map straight to Octopus teams. When someone leaves, their deploy access goes with everything else.
- Access can be short-lived too. With [OpenID Connect](https://octopus.com/docs/octopus-rest-api/openid-connect), GitHub Actions signs in to Octopus without a stored API key, and an [AWS account](https://octopus.com/docs/infrastructure/accounts/aws) can assume an IAM role per deployment instead of holding static keys. Nothing long-lived to leak or rotate.
- Every deployment, approval and config change lands in the [audit log](https://octopus.com/docs/security/users-and-teams/auditing). That covers a lot of what an audit asks for.
- Spinning infrastructure up and tearing it down can go through [runbooks](https://octopus.com/docs/runbooks) with the same permissions and audit trail, so test environments don't get forgotten and quietly run up costs.

**AI agents deploying things.**
Agents are starting to write code, open PRs and kick off deploys. (This repo was put together with an AI assistant, for what it's worth.)
That's the shadow CI/CD problem again, only faster: an agent with a cloud key can spin up whatever it decides it needs.
Octopus gives agents the same governed path as everyone else:
- Agents connect through the [Octopus MCP server](https://octopus.com/docs/octopus-ai/mcp) or an [agent API key](https://octopus.com/docs/api/authentication/create-an-api-key#creating-an-agent-api-key), so they get Octopus permissions, not cloud credentials.
- A Manual Intervention step can [block AI agents](https://octopus.com/docs/projects/built-in-step-templates/manual-intervention-and-approvals#block-ai-agents) from approving it, so a person still signs off on Production.
- The [audit log](https://octopus.com/docs/security/users-and-teams/auditing) can filter to AI events, so it's clear what an agent did versus a person.

Octopus is upfront that these agent controls aren't a security boundary on their own. Permissions are. So the agent's key should be scoped tightly, same as any service account.

**"We need a new environment."**
Normally that's cloning a pipeline and hunting down every spot the environment name is baked in.
Or it's a dev spinning up a large RDS instance "for testing" and leaving it running for three months.
In Octopus a permanent environment is just another step in the lifecycle plus its variables. The process and approvals come with it.
For short-lived ones there are [ephemeral environments](https://octopus.com/docs/projects/ephemeral-environments): a provisioning runbook builds the infrastructure from a template someone already sized and approved,
and a deprovisioning runbook tears it down. If nobody deploys to it for 7 days (configurable), Octopus tears it down automatically. No more forgotten RDS instances, expensive ECS clusters or idle Kubernetes nodes.

**A pile of Kubernetes clusters.**
Dev, Staging, Prod, maybe one per region or per customer. The [Kubernetes agent](https://octopus.com/docs/kubernetes/targets/kubernetes-agent)
runs in each cluster, YAML, Helm and Kustomize are built-in steps, and [tenants](https://octopus.com/docs/tenants) let one process hit all of them.
Teams already on GitOps can use [Argo CD in Octopus](https://octopus.com/docs/argo-cd/instances) for promotion and approvals.

**Every team rolled its own.**
Five teams, five ways to deploy, and no single view of what's in Production. Octopus gives one dashboard and one audit trail across Kubernetes,
cloud, VMs and older Windows apps, and [templates](https://octopus.com/docs/platform-hub/templates/project-templates) let a platform team set the standard process once.
