image_name := "localhost/gnome-search-yafti:dev"
default: rpm

build-container:
    #!/usr/bin/env bash
    echo "Building development container image..."
    podman build -t {{image_name}} -f Containerfile .

rpm: build-container
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Getting version..."
    # Version is defined via %global majmin_ver in the spec (Version: %{majmin_ver})
    VERSION=$(sed -n 's/^%global majmin_ver[[:space:]]\+//p' gnome-search-yafti.spec | head -n1)
    if [ -z "$VERSION" ]; then
        echo "Error: Failed to extract version from gnome-search-yafti.spec" >&2
        exit 1
    fi
    echo "Building gnome-search-yafti $VERSION..."

    # Create RPM build structure
    mkdir -p rpmbuild/{SOURCES,SPECS,BUILD,RPMS,SRPMS}

    # Create source tarball
    # Source0 is the GitHub tag archive (v%{version}.tar.gz), so create an
    # equivalent archive from the checkout with the full repository layout
    # (including src/) that %autosetup expects.
    echo "Creating source tarball..."
    git archive --format=tar.gz --prefix=gnome-search-yafti-${VERSION}/ HEAD > rpmbuild/SPECS/v${VERSION}.tar.gz

    # Copy spec file
    cp gnome-search-yafti.spec rpmbuild/SPECS/

    podman run --rm \
        --userns=keep-id \
        --volume "$(pwd):/workspace:Z" \
        --workdir /workspace \
        {{image_name}} \
        bash -c "
            set -euo pipefail

            # Build the SRPM through rpkg, matching the COPR build flow,
            # then rebuild it into the final RPMs.
            rpkg --path /workspace/rpmbuild/SPECS spec --outdir /workspace/rpmbuild/SRPMS
            rpkg --path /workspace/rpmbuild/SPECS srpm --outdir /workspace/rpmbuild/SRPMS
            rpmbuild --define '_topdir /workspace/rpmbuild' \
                     --rebuild /workspace/rpmbuild/SRPMS/*.src.rpm
        "

    echo "RPM build complete!"
    echo "Built packages:"
    find rpmbuild/RPMS -name "*.rpm" -type f
    find rpmbuild/SRPMS -name "*.rpm" -type f


bump-version version:
    #!/usr/bin/env bash
    set -euo pipefail

    VERSION="{{version}}"

    # Validate version format (should be like 1.2.3)
    if ! echo "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        echo "Error: Version must be in format X.Y.Z (e.g., 1.2.3)"
        exit 1
    fi

    echo "Bumping version to $VERSION..."

    # Check if working directory is clean
    if ! git diff --quiet || ! git diff --cached --quiet; then
        echo "Error: Working directory is not clean. Please commit or stash changes first."
        git status --porcelain
        exit 1
    fi

    # Update the version in gnome-search-yafti.spec (%global majmin_ver drives Version:)
    echo "Updating version in gnome-search-yafti.spec..."
    sed -i "s/^%global majmin_ver .*/%global majmin_ver $VERSION/" gnome-search-yafti.spec

    # Verify the change was made in gnome-search-yafti.spec
    if ! grep -q "^%global majmin_ver $VERSION$" gnome-search-yafti.spec; then
        echo "Error: Failed to update version in gnome-search-yafti.spec"
        exit 1
    fi

    echo "Version updated successfully in gnome-search-yafti.spec"
    git diff gnome-search-yafti.spec
    git add gnome-search-yafti.spec
    git commit -m "chore: bump version to v$VERSION"


commit version:
    #!/usr/bin/env bash
    set -euo pipefail

    VERSION="{{version}}"

    # Validate version format (should be like 1.2.3)
    if ! echo "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        echo "Error: Version must be in format X.Y.Z (e.g., 1.2.3)"
        exit 1
    fi

    echo "Tagging version $VERSION..."

    # Check if working directory is clean
    if ! git diff --quiet || ! git diff --cached --quiet; then
        echo "Error: Working directory is not clean. Please commit or stash changes first."
        git status --porcelain
        exit 1
    fi

    git push origin HEAD

    git tag "v$VERSION"
    git push origin "v$VERSION"
