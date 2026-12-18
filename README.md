# octopus-demo: Photo Drop

I wanted a quick, no-frills way to show CI/CD with **GitHub Actions + Octopus Deploy + S3**.
So this is a tiny static photo gallery: change a line of code, push, and watch it roll through the environments.

```
push to main ──► GitHub Actions (CI)            ──► Octopus Deploy (CD)
                 build → zip → push package         Development ─► Staging ─► [approve] ─► Production
                 create release → deploy Dev        upload to s3://octopus-photo-app/<env>/
```

GitHub builds it once. Octopus takes that same package and promotes it through the environments.
Nothing gets rebuilt along the way.

## The live sites

Each environment is a folder in one S3 bucket (`octopus-photo-app`, `ca-central-1`):

- Development (test): http://octopus-photo-app.s3-website.ca-central-1.amazonaws.com/development/
- Staging: http://octopus-photo-app.s3-website.ca-central-1.amazonaws.com/staging/
- Production: http://octopus-photo-app.s3-website.ca-central-1.amazonaws.com/production/

The banner at the top shows the environment (blue, amber, green) and the build number,
so you can see at a glance which version is where.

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

## Build locally

```bash
./scripts/build.sh            # output in dist/
cd dist && python3 -m http.server 8000
```
