export const open: (password: Uint8Array, salt: Uint8Array, header: Uint8Array,
  ciphertext: Uint8Array, memLimitBytes: number, opsLimit: number) => Promise<Uint8Array | null>;
