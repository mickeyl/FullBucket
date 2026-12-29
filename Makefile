.PHONY: app test run
app:
	Scripts/package_app.sh
test:
	swift test
run: app
	open "build/Full Bucket Downloader.app"

.PHONY: check-updates approve-updates
check-updates:
	python3 Scripts/approve_updates.py
approve-updates:
	python3 Scripts/approve_updates.py --approve
