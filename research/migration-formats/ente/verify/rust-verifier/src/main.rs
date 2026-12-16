//! Standalone verifier for the Ente Auth encrypted export format.
//! Mirrors rust/crates/auth/src/backup.rs and rust/crates/core/src/crypto/{argon,blob,stream,types}.rs
//! from the Ente monorepo (github.com/ente-io/ente), using the exact same crates:
//!   argon2 0.6.0, crypto_secretstream =0.2.0.
//!
//! Usage:
//!   ente-backup-verify decrypt <backup.json> <password>
//!   ente-backup-verify encrypt <plaintext-file> <password> <out.json> [memLimitBytes] [opsLimit]

use std::env;
use std::fs;
use std::process::ExitCode;

use argon2::{Algorithm, Argon2, Params as Argon2Params, Version};
use base64::{engine::general_purpose::STANDARD, Engine as _};
use crypto_secretstream::{
    Header as UpstreamHeader, Key as UpstreamKey, PullStream, PushStream, Stream, Tag,
};
use serde::{Deserialize, Serialize};

const ABYTES: usize = Stream::ABYTES; // 17 = 1 tag byte + 16-byte Poly1305 MAC
const KEY_BYTES: usize = 32;
const SALT_BYTES: usize = 16;
const HEADER_BYTES: usize = 24;

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Backup {
    version: u32,
    kdf_params: KdfParams,
    encrypted_data: String,
    encryption_nonce: String,
}

#[derive(Serialize, Deserialize, Clone)]
#[serde(rename_all = "camelCase")]
struct KdfParams {
    mem_limit: u64,
    ops_limit: u32,
    salt: String,
}

struct Params {
    mem_limit: u64,
    ops_limit: u32,
}

impl Params {
    // Same validation as ente_core::crypto::argon::Params::validate.
    fn validate(&self) -> Result<(), String> {
        if self.mem_limit < 8_192 {
            return Err(format!("memory limit {} below 8192", self.mem_limit));
        }
        if self.mem_limit % 1024 != 0 {
            return Err(format!(
                "memory limit {} is not a multiple of 1024",
                self.mem_limit
            ));
        }
        if self.ops_limit < 1 {
            return Err("ops limit below 1".into());
        }
        let max_memory = 4u64 * 1_073_741_824;
        let max_work = max_memory * 4;
        if self.mem_limit > max_memory
            || (self.mem_limit as u128) * (self.ops_limit as u128) > (max_work as u128)
        {
            return Err("password derivation exceeds supported resource limits".into());
        }
        Ok(())
    }
}

// Same KDF as ente_core::crypto::argon::derive_key: Argon2id v0x13, p=1,
// m_cost = mem_limit / 1024 (KiB), t_cost = ops_limit, dkLen = 32.
fn derive_key(password: &str, salt: &[u8; SALT_BYTES], params: &Params) -> Result<[u8; 32], String> {
    params.validate()?;
    let m_cost = (params.mem_limit / 1024) as u32;
    let argon2_params =
        Argon2Params::new(m_cost, params.ops_limit, 1, Some(KEY_BYTES)).map_err(|e| e.to_string())?;
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, argon2_params);
    let mut key = [0u8; KEY_BYTES];
    argon2
        .hash_password_into(password.as_bytes(), salt, &mut key)
        .map_err(|e| e.to_string())?;
    Ok(key)
}

fn validate_backup(raw: &[u8]) -> Result<(Params, [u8; 16], [u8; 24], Vec<u8>), String> {
    let backup: Backup = serde_json::from_slice(raw).map_err(|e| format!("invalid json: {e}"))?;
    if backup.version != 1 {
        return Err(format!("unsupported version {}", backup.version));
    }
    let params = Params {
        mem_limit: backup.kdf_params.mem_limit,
        ops_limit: backup.kdf_params.ops_limit,
    };
    params.validate()?;
    let salt: [u8; 16] = STANDARD
        .decode(&backup.kdf_params.salt)
        .map_err(|e| format!("salt base64: {e}"))?
        .try_into()
        .map_err(|_| "salt must be 16 bytes".to_string())?;
    let header_vec = STANDARD
        .decode(&backup.encryption_nonce)
        .map_err(|e| format!("nonce base64: {e}"))?;
    if header_vec.len() != HEADER_BYTES {
        return Err(format!(
            "encryptionNonce must be {HEADER_BYTES} bytes, got {}",
            header_vec.len()
        ));
    }
    let header: [u8; HEADER_BYTES] = header_vec
        .try_into()
        .map_err(|_| "encryptionNonce must be 24 bytes".to_string())?;
    let encrypted = STANDARD
        .decode(&backup.encrypted_data)
        .map_err(|e| format!("encryptedData base64: {e}"))?;
    if encrypted.len() < ABYTES {
        return Err(format!(
            "encryptedData is {} bytes, minimum {ABYTES}",
            encrypted.len()
        ));
    }
    Ok((params, salt, header, encrypted))
}

fn decrypt(path: &str, password: &str) -> Result<(), String> {
    let raw = fs::read(path).map_err(|e| e.to_string())?;
    let (params, salt, header, encrypted) = validate_backup(&raw)?;
    let key = derive_key(password, &salt, &params)?;
    let mut stream = PullStream::init(UpstreamHeader::from(header), &UpstreamKey::from(key));
    let mut buffer = encrypted;
    let tag = stream
        .pull(&mut buffer, &[])
        .map_err(|_| "secretstream pull failed (wrong password or corrupted file)".to_string())?;
    println!("TAG={:?}", tag);
    println!("FINAL={}", matches!(tag, Tag::Final));
    println!("PLAINTEXT_B64={}", STANDARD.encode(&buffer));
    Ok(())
}

fn encrypt(plaintext_path: &str, password: &str, out_path: &str) -> Result<(), String> {
    let plaintext = fs::read(plaintext_path).map_err(|e| e.to_string())?;

    // Use the same KDF parameters Ente's mobile app starts with
    // (SENSITIVE strength = MODERATE memory * factor, ops scaled), or the
    // explicit small parameters passed via env for fast fixtures.
    let mem_limit: u64 = env::var("KDF_MEM_LIMIT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(8_192);
    let ops_limit: u32 = env::var("KDF_OPS_LIMIT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(1);
    let params = Params {
        mem_limit,
        ops_limit,
    };
    let mut salt = [0u8; SALT_BYTES];
    rand_core::RngCore::fill_bytes(&mut rand_core::OsRng, &mut salt);
    let key = derive_key(password, &salt, &params)?;

    let (header, mut stream) = PushStream::init(rand_core::OsRng, &UpstreamKey::from(key));
    let mut buffer = plaintext;
    stream
        .push(&mut buffer, &[], Tag::Final)
        .map_err(|_| "secretstream push failed".to_string())?;

    let backup = Backup {
        version: 1,
        kdf_params: KdfParams {
            mem_limit: params.mem_limit,
            ops_limit: params.ops_limit,
            salt: STANDARD.encode(salt),
        },
        encrypted_data: STANDARD.encode(&buffer),
        encryption_nonce: STANDARD.encode(header.as_ref()),
    };
    fs::write(
        out_path,
        serde_json::to_vec(&backup).map_err(|e| e.to_string())?,
    )
    .map_err(|e| e.to_string())?;
    println!("WROTE={out_path}");
    println!("CIPHERTEXT_LEN={}", buffer.len());
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().collect();
    let result = match args.get(1).map(String::as_str) {
        Some("decrypt") if args.len() == 4 => decrypt(&args[2], &args[3]),
        Some("encrypt") if args.len() == 5 => encrypt(&args[2], &args[3], &args[4]),
        _ => Err(
            "usage: decrypt <backup.json> <password> | encrypt <plaintext> <password> <out.json> \
             (KDF_MEM_LIMIT / KDF_OPS_LIMIT env vars select the KDF parameters; defaults 8192/1)"
                .into(),
        ),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("ERROR: {message}");
            ExitCode::FAILURE
        }
    }
}
