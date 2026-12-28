# Automated Testing — Engineering Validation Platform

## Overview

The Engineering Validation Platform (EVP) uses pytest to execute automated Python tests for its three application services:

- Results API
- Reporting API
- Simulator

Each service maintains its own Python virtual environment and test suite.

## Unit Tests

Unit tests are located in the `tests/unit/` directory of each service.

Run the tests from the project root using:

### Results API

```bash
(cd services/results-api && .venv/bin/python -m pytest tests/unit -q)
```

### Reporting API

```bash
(cd services/reporting-api && .venv/bin/python -m pytest tests/unit -q)
```

### Simulator

```bash
(cd services/simulator && .venv/bin/python -m pytest tests/unit -q)
```

The commands above assume the service's virtual environment and test dependencies have already been installed.

## Verified Results

Local execution on December 14, 2026:

| Service | Tests Passed | Tests Failed |
|---|---:|---:|
| Results API | 441 | 0 |
| Reporting API | 394 | 0 |
| Simulator | 375 | 0 |
| **Total** | **1,210** | **0** |

All 1,210 unit tests passed.

The Results API and Reporting API runs each reported one Starlette `httpx` deprecation warning. Neither warning caused a test failure.

## Integration Tests

Database integration tests are available for the Results API and Reporting API under `tests/integration/`.

These tests have not yet been executed as part of this verification. They should be run against an isolated test database.

## CI/CD Integration

The next project milestone is to execute these automated tests through a GitHub Actions CI/CD pipeline before building, publishing, and deploying Docker images.

Passing local unit tests does not by itself establish that the GitHub Actions pipeline has passed.
