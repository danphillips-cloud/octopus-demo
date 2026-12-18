# octopus-demo: Photo Drop

A tiny static photo gallery used to demo CI/CD with **GitHub Actions + Octopus Deploy + S3**.

```
push to main ──► GitHub Actions (CI)          ──► Octopus Deploy (CD)
                 build → zip → push package       Development ─► [approve] ─► Production
                 create release → deploy Dev      S3 upload to s3://<bucket>/<env>/
```

**The demo:** drop a new photo into `site/photos/`, push, and watch it appear on the
Development site within a minute or two. Then approve it in Octopus and watch it reach Production.
The banner at the top of the page shows which environment and build you're looking at.

## What's in the repo

| Path | What it is |
|---|---|
| `site/` | The app: `index.html`, `style.css`, `photos/` |
| `scripts/build.sh` | CI build: copies `site/` to `dist/`, generates `photos.json` and `version.json` |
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
4. An IAM user (or role) for Octopus that can `s3:ListBucket` on the bucket and `s3:GetObject`/`s3:PutObject`/`s3:PutObjectAcl` on `YOUR-BUCKET/*`.

Each environment deploys to its own folder, so you get:
- `http://YOUR-BUCKET.s3-website-REGION.amazonaws.com/development/`
- `http://YOUR-BUCKET.s3-website-REGION.amazonaws.com/production/`

### 2. Octopus: account and environments

1. **Deploy → Manage → Accounts → Add Account → AWS Account**. Paste the IAM access key and secret. Name it `AWS Demo`.
2. **Infrastructure → Environments**: make sure you have `Development` and `Production`
   (the names matter: the workflow deploys to `Development`, and the CSS colours the banner by name).
   The default lifecycle (Development, Staging, Production) works as is: CI deploys to Development and you promote from there.

### 3. Octopus: project variables

In the **OctoDemo** project → **Variables**:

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

**Step 2: Upload a package to an AWS S3 bucket** ([docs](https://octopus.com/docs/deployments/aws/s3))
- Name: `Upload site to S3`
- **AWS account:** the variable `AWS.Account`. **Region:** `#{S3.Region}`
- **Package:** feed `Octopus Server (built-in)`, package ID `photodrop`
- **Bucket name:** `#{S3.BucketName}`
- **Package options:** *Individual files from the package*
  - **Add a file selection** → *Multiple files*
  - **Files include:** `**/*`
  - **Bucket key prefix:** `#{Octopus.Environment.Name | ToLower}/`
  - **Canned ACL:** `bucket-owner-full-control` (public reads come from the bucket policy, not object ACLs)

Make sure step 1 (approval) sits above step 2.

The page works out its own banner: the environment comes from the folder it's served from
(`/development/`, `/production/`) and the release number from `version.json`, which CI writes at build time.
So the S3 step needs no variable substitution.

> If the browser downloads `index.html` instead of showing it, the files went up without a
> content type: add metadata `Content-Type` = `text/html` on a separate *Single file* selection
> for `index.html` (key `#{Octopus.Environment.Name | ToLower}/index.html`).
>
> This step only uploads, it never deletes, so a photo removed from the repo stays in the bucket.
> That's fine for a demo.

Save. Because this project uses version control, Octopus commits the process to `.octopus/` on `main`.

### 5. GitHub: connect Actions to Octopus

1. In Octopus, create an API key: profile menu → **My API Keys → New API Key**
   (for anything beyond a demo, use a service account, or OIDC with `OctopusDeploy/login`).
2. In GitHub → repo **Settings → Secrets and variables → Actions**:
   - **Secret** `OCTOPUS_API_KEY` = the API key
   - **Variable** `OCTOPUS_URL` = `https://danphillips.octopus.app`
   - **Variable** `OCTOPUS_PROJECT` = the Octopus project name (defaults to `OctoDemo`)
   - **Variable** `OCTOPUS_SPACE` = only if not `Default`

> The very first release needs a `photodrop` package in the built-in feed. The first workflow run
> pushes it before creating the release, so just run it (Actions tab → **Build and deploy → Run workflow**).

---

## Running the demo

1. Open the Development and Production URLs side by side.
2. Add a photo: copy any `.jpg` into `site/photos/` (or drag one in via the GitHub web UI), commit to `main`.
3. **GitHub → Actions**: watch *Build and deploy* build, package, and hand off to Octopus.
4. **Octopus → Project → Releases**: a new release (e.g. `1.0.4`) deploys to Development. Refresh the Development site: the new photo is there and the banner shows the new build number (the package version).
5. Click **Deploy to Production** in Octopus. It pauses at *Approve production*. Assign it to yourself, approve, and it uploads.
6. Refresh Production: same photo, green banner, same build number. Same package, promoted, not rebuilt.

Bonus: deploy an older release to Production to show a one-click rollback.

## Build locally

```bash
./scripts/build.sh            # output in dist/
cd dist && python3 -m http.server 8000
```
