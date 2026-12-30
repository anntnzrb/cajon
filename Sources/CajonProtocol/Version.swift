/// The only place that sets the version. A new one on `main` publishes a release, and
/// `nix/package.nix` reads it from this line.
package let version = "0.2.2"
