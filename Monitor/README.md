# Full Bucket monitor

The read-only Linux service compares the live site to a single public GitHub commit every six hours. It fetches product pages even if their advertised version stays the same. On the first run it hashes every current package. Later requests use HTTP ETags. An unchanged ETag is a server assertion, so a change hidden behind a stale validator can go unnoticed until the next full scan. The downloader independently verifies the actual downloaded bytes.

New packages are expanded with libarchive in temporary storage and checked with the shared audit code. The monitor flags unexpected paths, identifiers, installer scripts, version mismatches, missing variants, rollbacks and changed checksums. A failed check stops the scan. Resolve the reported problem and rerun it to check the remainder. Neither a matching file layout nor a checksum establishes the author of an unsigned binary.

## Run the service

Use Docker Compose on a host with outbound HTTPS and SMTP. Copy this directory and the two Python files named in the Dockerfile, preserving their relative paths. From the directory containing this README:

1. Create a private state directory with `install -d -m 700 -o 65534 -g 65534 state`.
2. Create an untracked `monitor.env` with `MAIL_FROM`, `MAIL_TO`, `SMTP_HELO` and `SMTP_HOST`, one assignment per line. Use a valid sender, the host’s public DNS name for HELO and the recipient’s mail exchanger or an authorized relay supporting STARTTLS on port 25. The container needs no GitHub credentials, signing keys or Docker socket.
3. Run `docker compose -p fullbucket-monitor up -d --build`. Use the same command after changing the monitor code. Inspect `docker compose -p fullbucket-monitor logs --tail 20` and `state/result.json`. Restart the service for an immediate scan. To force a full rehash, remove only `state/tags.json` while stopped.
4. The first result and each changed result generate mail. Failed delivery retries after 15 minutes. A return to normal generates one all-clear. Check Docker health separately to detect a stopped monitor or prolonged failure.

## Review on macOS

Use Python 3.10+ and the normal build prerequisites. In a clean, current checkout of master run `make check-updates` for a read-only comparison or `make approve-updates` to review and publish. Both use the downloader’s own catalog parser and independently fetch the new packages on the Mac. Compare the printed SHA-256 values with the notification and review the diff. If anything is unexpected, cancel and investigate with the manual audit instructions in the project README.

Only type `APPROVE` if you trust every candidate. The command checks installer choices without installing plug-ins, signs the list using the local Keychain, runs the test suite, commits the three metadata files and pushes master. It then verifies the live files with retries for GitHub caches. If a push fails, inspect the local commit before retrying. The next server scan picks up the published metadata. No app release is needed.

Run `python3 -m unittest discover -s Scripts` from the repository root for offline monitor tests.
