# InstrumentKit

InstrumentKit is a Swift CLI and Xcode package for automated hitch detection with lightweight root-cause attribution. It is built for scriptable workflows where Instruments itself is too GUI-centric: local scripts, CI, and regression checks.

## What It Does

- Parses exported `xctrace` XML and computes global and per-screen hitch rate.
- Ranks the slowest SwiftUI view bodies to spotlight likely root causes.
- Emits update-diff style alerts when a view body or update node fires far more often than expected.
- Outputs either human-readable text or structured JSON for CI.
- Accepts `.trace` bundles by attempting `xcrun xctrace export` automatically before analysis.

## MVP Workflow

```bash
swift run instrumentkit analyze \
  --input Tests/InstrumentKitCoreTests/Fixtures/sample-export.xml \
  --deadline-ms 16 \
  --top 3 \
  --format text
```

JSON output for CI:

```bash
swift run instrumentkit analyze \
  --input Tests/InstrumentKitCoreTests/Fixtures/sample-export.xml \
  --deadline-ms 16 \
  --top 3 \
  --format json \
  --fail-above-rate 0.05
```

## Recording With `xctrace`

When `xcrun xctrace` is available, the CLI can record a trace, export it, and analyze it in one shot:

```bash
swift run instrumentkit record \
  --app /path/to/MyApp.app \
  --template "Animation Hitches" \
  --time-limit 10s \
  --launch-arg -UITestScenario \
  --launch-arg FeedScroll \
  --deadline-ms 16 \
  --format json
```

Useful options:

- `--trace-output`: Persist the raw `.trace` bundle instead of using a temporary file.
- `--export-output`: Persist the exported XML instead of using a temporary file.
- `--device`: Forward a specific device destination to `xctrace record`.
- `--fail-above-rate`: Exit with status code `3` when the global hitch rate exceeds a threshold.

## Output Shape

Example JSON:

```json
{
  "deadlineMS" : 16,
  "globalHitchRate" : 0.375,
  "screens" : [
    {
      "frameCount" : 5,
      "hitchCount" : 2,
      "hitchRate" : 0.4,
      "screen" : "HomeScreen"
    }
  ],
  "topSlowViewBodies" : [
    {
      "averageDurationMS" : 19.15,
      "hitchCount" : 4,
      "maxDurationMS" : 21.8,
      "sampleCount" : 4,
      "screen" : "HomeScreen",
      "totalDurationMS" : 76.6,
      "viewName" : "LandmarkListItemView.body"
    }
  ],
  "updateAlerts" : [
    {
      "action" : "tap-favorite",
      "occurrences" : 47,
      "threshold" : 20,
      "viewName" : "LandmarkListItemView unnecessary updates"
    }
  ]
}
```

## Heuristics And Limits

`xctrace` export formats are not fully stable or publicly documented. InstrumentKit therefore uses resilient heuristics:

- It scans XML generically rather than requiring one exact schema.
- It classifies frame, hitch, update, and view-body nodes by labels, paths, and timing fields.
- It falls back to frame estimation when the export does not expose explicit frame rows.

That makes it practical for CI and prototypes, but you should treat attribution as best-effort unless you control the export format in your own pipeline.

## GitHub Actions

The repo includes a starter workflow at [`.github/workflows/hitch-check.yml`](/Users/tejasvinichawla/Downloads/new/InstrumentKit/.github/workflows/hitch-check.yml) that:

- Builds and tests the package.
- Runs the analyzer against the included fixture.
- Fails the job when hitch rate exceeds the configured threshold.

Swap the fixture input for your real exported XML or a trace-producing UI test job once you have a demo app wired in.
