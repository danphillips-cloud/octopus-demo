# octopus-demo: Photo Drop

I wanted a quick, no-frills way to show CI/CD with **GitHub Actions + Octopus Deploy + S3**.
So this is a tiny static photo gallery: change a line of code, push, and watch it roll through the environments.

## Architecture

```mermaid
flowchart LR
    dev["Me: git push to main"] --> gha

    subgraph GitHub["GitHub Actions (CI)"]
        gha["Build site<br/>zip photodrop.1.0.N"]
    end

    subgraph Octopus["Octopus Deploy (CD), project OctoDemo"]
        feed[("Built-in feed<br/>photodrop packages")]
        rel["Release<br/>pins package version<br/>+ process from .octopus/"]
        d["Development"]
        s["Staging"]
        gate{{"Approve production<br/>(manual intervention)"}}
        p["Production"]
        feed --> rel --> d --> s --> gate --> p
    end

    gha -- "push package,<br/>create release,<br/>deploy to Dev" --> feed

    subgraph AWS["AWS S3: octopus-photo-app (ca-central-1)"]
        s3d["/development/"]
        s3s["/staging/"]
        s3p["/production/"]
    end

    d --> s3d
    s --> s3s
    p --> s3p
```

**Where the credentials live:**

| Credential | Stored in | Used by |
|---|---|---|
| Octopus API key | GitHub Actions secret `OCTOPUS_API_KEY` | The workflow, to push packages and create and deploy releases |
| AWS access key | Octopus AWS account, through the `AWS.Account` variable | The S3 upload step |
| Nothing | This repo | It's public, so no secrets go here |

GitHub never touches AWS, and Octopus never needs GitHub credentials to deploy. Each side holds only the key it needs.

## The live sites

Each environment is a folder in one S3 bucket (`octopus-photo-app`, `ca-central-1`):

- Development (test): http://octopus-photo-app.s3-website.ca-central-1.amazonaws.com/development/
- Staging: http://octopus-photo-app.s3-website.ca-central-1.amazonaws.com/staging/
- Production: http://octopus-photo-app.s3-website.ca-central-1.amazonaws.com/production/

The banner at the top shows the environment (blue, amber, green) and the build number,
so you can see at a glance which version is where.

## Build once, deploy many

The core idea: **GitHub builds the package once, and Octopus promotes that exact package** from Development to Staging to Production.
Nothing gets rebuilt per environment, so what I tested in Staging is byte-for-byte what ships to Production.
The build number in the banner proves it: it's the same on every site once a release has been promoted.

<!-- Screenshot placeholder: one release (e.g. 1.0.4) deployed to all three environments on the OctoDemo dashboard -->
<!-- ![One release across Development, Staging and Production](docs/release-across-environments.png) -->

Why each Octopus piece is there:

- **Lifecycle (Development → Staging → Production):** enforces the promotion order. A release can't reach Production without passing through the earlier environments first.
- **Environment-scoped step:** the "Approve production" manual intervention runs only in Production, so Dev and Staging deploy hands-off while Production gets a human gate.
- **Releases:** a release snapshots the package version and the deployment process together, which is why rolling back is just redeploying an older release.
- **Project variables:** `AWS.Account` keeps credentials out of the process and out of the repo. The bucket key prefix `#{Octopus.Environment.Name | ToLower}/` lets one step serve every environment.
- **Config-as-code (`.octopus/`):** the deployment process is versioned in Git next to the app. Changes to the process get commits and history like any code change, and each release records which commit it used.

## What's in here

| Path | What it is |
|---|---|
| `site/config.js` | The demo knobs: title, tagline, theme colour |
| `site/` | The rest of the app: `index.html`, `style.css`, and sample photos in `photos/` |
| `scripts/build.sh` | The "build": copies `site/` to `dist/`, writes `photos.json` and `version.json` |
| `.github/workflows/deploy.yml` | CI: build, zip, push to Octopus, create a release, deploy to Development |
| `.octopus/` | Octopus config-as-code. The deployment process lives here and Octopus commits to it when I save in the UI |

No credentials live in this repo (it's public). AWS keys stay in Octopus, and the Octopus API key stays in GitHub secrets.

## How I set it up

### AWS

1. Created the bucket `octopus-photo-app` in `ca-central-1`.
2. Turned on **Static website hosting** with `index.html` as the index document.
3. Turned off **Block public access** for the bucket and added a public-read bucket policy:
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [{
       "Effect": "Allow",
       "Principal": "*",
       "Action": "s3:GetObject",
       "Resource": "arn:aws:s3:::octopus-photo-app/*"
     }]
   }
   ```
4. Created an IAM user for Octopus with an access key, allowed to list the bucket and put objects in it.

### Octopus

- **Project:** `OctoDemo`, version controlled against this repo (Octopus writes to `.octopus/` on `main`).
- **Account:** an AWS account with the IAM access key and secret.
- **Variable:** `AWS.Account` (type AWS Account) pointing at that account.
- **Lifecycle:** Development → Staging → Production.
- **Process, two steps:**
  1. **Manual Intervention Required**, named "Approve production", that runs only in Production.
  2. **Upload a package to an AWS S3 bucket** ([docs](https://octopus.com/docs/deployments/aws/s3)):
     - AWS account: `AWS.Account`, region `ca-central-1`
     - Package: `photodrop` from the built-in feed
     - Bucket: `octopus-photo-app`
     - Individual files from the package → Multiple files, pattern `**/*`
     - Bucket key prefix: `#{Octopus.Environment.Name | ToLower}/`
     - Canned ACL: `bucket-owner-full-control` (public reads come from the bucket policy)
- **Seed package:** the step's package picker stays empty until the feed has a package, so I uploaded
  `photodrop.1.0.0.zip` once by hand (Deploy → Packages → Upload). After that, CI keeps the feed fed.

### GitHub

In **Settings → Secrets and variables → Actions**:

- Secret `OCTOPUS_API_KEY`: an Octopus API key
- Variable `OCTOPUS_URL`: `https://danphillips.octopus.app`
- Variable `OCTOPUS_PROJECT`: `OctoDemo`

The workflow runs on pushes to `main` that touch `site/`, `scripts/` or the workflow itself.
It packages `photodrop.1.0.<run number>` and lets Octopus pick the release number.

## Running the demo (about two minutes)

The demo is a code change, because that's what a pipeline is for.
All the knobs are at the top of [`site/config.js`](site/config.js):

```js
window.PHOTO_DROP = {
  title: "Photo Drop",
  tagline: "A tiny app for showing CI/CD with GitHub Actions and Octopus Deploy.",
  themeColor: "#ff7a59",   // try "#8b5cf6" (purple) or "#22c55e" (green)
};
```

1. **Before:** open the Development, Staging and Production URLs side by side. They all show the same build.
2. **Change something:** in VS Code, change `title` or `themeColor` in `site/config.js`, then commit and push to `main`.
3. **CI:** in **Actions → Build and deploy**, GitHub builds, packages `photodrop.1.0.<run>` and hands it to Octopus.
4. **Development:** Octopus creates the release and deploys it to Development automatically. Refresh: new colour, new build number.
5. **Staging:** in Octopus, promote the release to Staging (**Deploy to Staging**). Refresh Staging and it matches Development.
6. **Production:** promote it to Production (**Deploy to Production**). It stops at "Approve production" until I approve it, then deploys.
   Same package, same build number: promoted, not rebuilt.
7. **Rollback:** in Octopus, open the previous release and click **Deploy to Production** (or **Redeploy** it).
   Refresh Production and the old title and colour are back, in seconds, with no code change.

Tip: if a refresh still shows the old look, the browser cached `config.js`. Do a hard refresh (Cmd+Shift+R).

## Lessons learned

- **Check the AWS secret key.** My first deploy failed because the key in the Octopus account didn't match the IAM user's.
  If the S3 step gets access denied, re-paste both halves of the key.
- **Unset variables fail quietly.** I started with the bucket name in a variable and hadn't actually set it,
  so the step had no bucket to upload to. Now the bucket name is set directly on the step.
- **Release numbers can clash.** CI first forced the release number to match the package version, and that collided with
  a release I'd created by hand while testing. Now Octopus picks the next release number, and the package version is what shows on the page.
- **An empty feed means no package picker.** Upload one package by hand first.
- **S3 website hosting is HTTP only.** No SSL without putting CloudFront (or similar) in front. That's fine for a demo.
- **S3 isn't the source of truth, the repo is.** I tried uploading a photo straight to the bucket and it never showed up, because the page only knows about the photos that were in the build.
- **Pipelines ship code, not content.** Pushing photos through CI/CD felt clunky, so the demo became a code change (title or colour) instead. The gallery is seeded with sample photos (generated, no licensing to worry about).
- **The S3 step only uploads.** A photo deleted from the repo stays in the bucket until I remove it there.

## What I'd do in production

This is a demo, so I took shortcuts on purpose. For a real system I'd change:

- **OIDC instead of static keys.** GitHub Actions can sign in to Octopus with OIDC (`OctopusDeploy/login`), and Octopus can assume an AWS IAM role with OIDC. Then there are no long-lived API keys or AWS access keys to leak or rotate.
- **A service account, not my personal API key.** CI should use its own identity with only the permissions it needs.
- **CloudFront in front of S3.** That gives HTTPS, a custom domain and caching, and lets the bucket stay private (origin access control) instead of public.
- **Notifications.** A Slack step on deploy success or failure, and on the approval waiting, so nobody has to watch the dashboard.
- **Runbooks.** Octopus runbooks for operational tasks such as invalidating the CloudFront cache or emptying an environment's folder.
- **Retention policies.** Clean up old releases and packages in the built-in feed automatically.
- **Deleting stale files.** The S3 step only uploads. I'd add an `aws s3 sync --delete` or a cleanup step so removed files disappear too.

## Build locally

```bash
./scripts/build.sh            # output in dist/
cd dist && python3 -m http.server 8000
```
