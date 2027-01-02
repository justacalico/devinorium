//! TOTP (RFC 6238) setup and verification.

use totp_rs::{Algorithm, Builder, Secret};

/// A newly generated TOTP secret, with the otpauth URI for QR enrollment.
pub struct TotpSetup {
    pub secret_base32: String,
    pub otpauth_uri: String,
}

fn totp_from_secret(
    secret: Secret,
    issuer: &str,
    account: &str,
) -> Result<totp_rs::Totp, totp_rs::TotpError> {
    Builder::new()
        .with_algorithm(Algorithm::SHA1)
        .with_digits(6)
        .with_skew(1)
        .with_step_duration(30)
        .with_secret(secret)
        .with_issuer(Some(issuer))
        .with_account_name(account)
        .build()
}

/// Generate a new random TOTP secret bound to `issuer`/`account`.
pub fn generate(issuer: &str, account: &str) -> anyhow::Result<TotpSetup> {
    let secret = Secret::generate();
    let secret_b32 = secret.to_base32();
    let totp =
        totp_from_secret(secret, issuer, account).map_err(|e| anyhow::anyhow!("totp init: {e}"))?;
    let uri = totp
        .to_url()
        .map_err(|e| anyhow::anyhow!("totp url: {e}"))?;
    Ok(TotpSetup {
        secret_base32: secret_b32,
        otpauth_uri: uri,
    })
}

/// Verify a 6-digit code against a base32-encoded secret.
///
/// Uses a ±1 step window to tolerate clock skew. Comparison is constant-time.
pub fn verify(secret_base32: &str, code: &str) -> bool {
    let Ok(secret) = Secret::try_from_base32(secret_base32) else {
        return false;
    };
    let Ok(totp) = totp_from_secret(secret, "devinorium", "user") else {
        return false;
    };
    totp.check_current(code).is_some()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generate_and_verify_current_code() {
        let setup = generate("devinorium", "alice").unwrap();
        let secret = Secret::try_from_base32(&setup.secret_base32).unwrap();
        let totp = totp_from_secret(secret, "devinorium", "alice").unwrap();
        let code = totp.generate_current().to_string();
        assert!(verify(&setup.secret_base32, &code));
        assert!(!verify(&setup.secret_base32, "000000"));
    }
}
