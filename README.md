# octopus-demo: Photo Drop

A tiny static photo gallery used to demo CI/CD with **GitHub Actions + Octopus Deploy + S3**.

```
push to main ──► GitHub Actions (CI)          ──► Octopus Deploy (CD)
                 build → zip → push package       Development ─► [approve] ─► Production
                 create release → deploy Dev      aws s3 sync to s3://<bucket>/<env>/
```

**The demo:** drop a new photo into `site/photos/`, push, and watch it appear on the
Development site within a minute or two. Then approve it in Octopus and watch it reach Production.
The banner at the top of the page shows which environment and release you're looking at.

## What's in the repo

| Path | What it is |
|---|---|
| `site/` | The app: `index.html`, `style.css`, `photos/` |
| `scripts/build.sh` | CI build: copies `site/` to `dist/` and generates `photos.json` |
| `scripts/deploy-s3.sh` | The script body for the Octopus step (paste it in) |
| `.github/workflows/deploy.yml` | CI: build, package, push to Octopus, create release, deploy to Development |
| `.octopus/` | Octopus config-as-code (the deployment process gets saved here by Octopus) |

No credentials live in this repo. AWS keys stay in Octopus, and the Octopus API key stays in GitHub secrets.

---

## One-time setup (about 15 minutes)

### 1. AWS: one S3 bucket with static website hosting

1. Create a bucket, e.g. `photodrop-demo-<something-unique>`.
2. **Properties → Static website hosting → Enable**, index document `index.html`.
3. **Permissions → Block public access**: turn it off for this bucket, then add a bucket policy allowing public reads:
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [{
       "Effect": "Allow",
       "Principal": "*",
       "Action": "s3:GetObject",
       "Resource": "arn:aws:s3:::YOUR-BUCKET/*"
     }]
   }
   ```
4. An IAM user (or role) for Octopus that can `s3:ListBucket` on the bucket and `s3:PutObject`/`s3:DeleteObject` on `YOUR-BUCKET/*`.

Each environment deploys to its own folder, so you get:
- `http://YOUR-BUCKET.s3-website-REGION.amazonaws.com/development/`
- `http://YOUR-BUCKET.s3-website-REGION.amazonaws.com/production/`

### 2. Octopus: account and environments

1. **Deploy → Manage → Accounts → Add Account → AWS Account**. Paste the IAM access key and secret. Name it `AWS Demo`.
2. **Infrastructure → Environments**: make sure you have `Development` and `Production`
   (the names matter: the workflow deploys to `Development`, and the CSS colours the banner by name).
   The project's default lifecycle should go Development then Production.

### 3. Octopus: project variables

In the **Photo Drop** project → **Variables**:

| Name | Value | Type |
|---|---|---|
| `AWS.Account` | `AWS Demo` | AWS Account |
| `S3.BucketName` | your bucket name | Text |
| `S3.Region` | e.g. `us-east-1` | Text |

### 4. Octopus: the deployment process (two steps)

In **Process Editor → Add Step**:

**Step 1: Manual Intervention Required** (the approval gate)
- Name: `Approve production`
- Instructions: `Check the Development site, then approve.`
- **Environments → Run only for:** `Production`

**Step 2: Run an AWS CLI Script**
- Name: `Sync site to S3`
- **Execution location:** Run once on a worker (the default dynamic worker is fine)
- **AWS account:** use the variable `AWS.Account`. **Region:** `#{S3.Region}`
- **Script source:** Inline, **Bash**: paste the contents of [`scripts/deploy-s3.sh`](scripts/deploy-s3.sh)
- **Referenced packages → Add:** feed `Octopus Server (built-in)`, package ID `photodrop`,
  name `photodrop`, and tick **Extract package during deployment**.

> If the step log says `aws: command not found`, set the step's **Container Image** to
> `octopusdeploy/worker-tools:ubuntu.22.04` (it has the AWS CLI).

Save. Because this project uses version control, Octopus commits the process to `.octopus/` on `main`.

### 5. GitHub: connect Actions to Octopus

1. In Octopus, create an API key: profile menu → **My API Keys → New API Key**
   (for anything beyond a demo, use a service account, or OIDC with `OctopusDeploy/login`).
2. In GitHub → repo **Settings → Secrets and variables → Actions**:
   - **Secret** `OCTOPUS_API_KEY` = the API key
   - **Variable** `OCTOPUS_URL` = `https://danphillips.octopus.app`
   - **Variable** `OCTOPUS_PROJECT` = the Octopus project name (defaults to `Photo Drop`)
   - **Variable** `OCTOPUS_SPACE` = only if not `Default`

> The very first release needs a `photodrop` package in the built-in feed. The first workflow run
> pushes it before creating the release, so just run it (Actions tab → **Build and deploy → Run workflow**).

---

## Running the demo

1. Open the Development and Production URLs side by side.
2. Add a photo: copy any `.jpg` into `site/photos/` (or drag one in via the GitHub web UI), commit to `main`.
3. **GitHub → Actions**: watch *Build and deploy* build, package, and hand off to Octopus.
4. **Octopus → Project → Releases**: a new release (e.g. `1.0.4`) deploys to Development. Refresh the Development site: the new photo is there and the banner shows the new release.
5. Click **Deploy to Production** in Octopus. It pauses at *Approve production*. Assign it to yourself, approve, and it syncs.
6. Refresh Production: same photo, green banner, same release number. Same package, promoted, not rebuilt.

Bonus: deploy an older release to Production to show a one-click rollback.

## Build locally

```bash
./scripts/build.sh            # output in dist/
cd dist && python3 -m http.server 8000
```
