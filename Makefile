.PHONY: app test run
app:
	Scripts/package_app.sh
test:
	swift test
run: app
	open "build/Full Bucket Downloader.app"
