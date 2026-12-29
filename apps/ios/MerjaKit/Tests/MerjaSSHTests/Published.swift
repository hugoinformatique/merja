import Foundation

/// La vraie version 1.1.1 publiée : sa signature et le BLAKE2b-512 de son binaire x86_64. Rien ici n'est
/// fabriqué par le code essayé.
enum Published {
  static let version = "1.1.1"
  static let digest =
    "802f7ace9a83750af8696353d6d91219242277c4b18d7f6c47dc7922b6e805df5057dc35cfe760746c6d0ff251df7762a434012f6cc8af8fc553b2184435d948"
  static let signature =
    "dW50cnVzdGVkIGNvbW1lbnQ6IHNpZ25hdHVyZSBmcm9tIHRhdXJpIHNlY3JldCBrZXkKUlVUNG1sNEluRnpveTI2bTRjaVM4Q2ZIMThWN29LeENGcmk1NmlrSHlrZXgrYUk0REhibHllZitsRS92WGM4L2VuYnhvUjlhY0dQalZsUU1abGhxODVMZ0MranJoOUhybkFFPQp0cnVzdGVkIGNvbW1lbnQ6IHRpbWVzdGFtcDoxNzk4NTM4ODI5CWZpbGU6bWVyamEtYWdlbnQteDg2XzY0CXZlcnNpb246MS4xLjEKRzVwWEp5bWJiZ0VsN3c0VC93VmVySXB0SEsxS3FVeUJoYTB3WlNjUUtHNkZ0a1cwMDhZekMzdGxpTWxqUFlPdEExQWh3T3daWGtrMmJGTG9DUDVBQkE9PQo="
}
