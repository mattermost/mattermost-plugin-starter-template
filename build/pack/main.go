// Command pack writes a Mattermost plugin bundle as a .tar.gz with Unix
// permission bits, independent of the host filesystem.
//
// Windows does not store Unix executable bits, so bsdtar (the tar.exe shipped
// with Windows) writes every regular file as 0666. Mattermost extracts plugin
// files using the tar header mode (see server/channels/app/extract_plugin_tar.go)
// and then executes server/dist/plugin-<os>-<arch>, so a 0666 binary fails with
// "permission denied" on fork/exec. This tool sets executable bits explicitly.
//
// Usage:
//
//	pack <plugin-dir> <output.tar.gz>
//
// <plugin-dir> is normally dist/<plugin-id>.
package main

import (
	"archive/tar"
	"compress/gzip"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: pack <plugin-dir> <output.tar.gz>")
		os.Exit(2)
	}

	pluginDir, err := filepath.Abs(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	outputPath, err := filepath.Abs(os.Args[2])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	if err := pack(pluginDir, outputPath); err != nil {
		fmt.Fprintln(os.Stderr, "pack:", err)
		os.Exit(1)
	}
}

func pack(pluginDir, outputPath string) (err error) {
	info, err := os.Stat(pluginDir)
	if err != nil {
		return err
	}
	if !info.IsDir() {
		return fmt.Errorf("plugin path %s is not a directory", pluginDir)
	}

	out, err := os.Create(outputPath) //nolint:gosec // path comes from the build script
	if err != nil {
		return err
	}
	defer func() {
		if cerr := out.Close(); cerr != nil && err == nil {
			err = cerr
		}
	}()

	gzw := gzip.NewWriter(out)
	tw := tar.NewWriter(gzw)
	defer func() {
		if cerr := tw.Close(); cerr != nil && err == nil {
			err = cerr
		}
		if cerr := gzw.Close(); cerr != nil && err == nil {
			err = cerr
		}
	}()

	rootName := filepath.Base(pluginDir)

	return filepath.WalkDir(pluginDir, func(path string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}

		rel, err := filepath.Rel(pluginDir, path)
		if err != nil {
			return err
		}
		rel = filepath.ToSlash(rel)

		name := rootName
		if rel != "." {
			name = rootName + "/" + rel
		}

		info, err := d.Info()
		if err != nil {
			return err
		}

		// Plugin bundles should not contain symlinks; skip them rather than
		// writing an entry that does not round-trip on Windows.
		if info.Mode()&os.ModeSymlink != 0 {
			return nil
		}

		header, err := tar.FileInfoHeader(info, "")
		if err != nil {
			return err
		}
		header.Name = name
		header.Uid = 0
		header.Gid = 0
		header.Uname = ""
		header.Gname = ""

		switch {
		case info.IsDir():
			header.Mode = 0o755
			if !strings.HasSuffix(header.Name, "/") {
				header.Name += "/"
			}
		case strings.Contains(name, "/server/dist/plugin-"):
			header.Mode = 0o755
		default:
			header.Mode = 0o644
		}

		err = tw.WriteHeader(header)
		if err != nil {
			return err
		}

		if info.IsDir() {
			return nil
		}

		file, err := os.Open(path) //nolint:gosec // path comes from walking pluginDir
		if err != nil {
			return err
		}
		_, copyErr := io.Copy(tw, file)
		closeErr := file.Close()
		if copyErr != nil {
			return copyErr
		}
		return closeErr
	})
}
