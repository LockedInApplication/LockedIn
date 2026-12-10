"use client";

import Link from "next/link";
import styles from "../styles/authForms.module.scss";
import { authClient } from "@/utils/authCLient";
import { ERROR_MESSAGES } from "./errorCode";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { authEntryLink, safeMemberReturnTo, verificationPath } from "@/features/auth/member-entry";

type LoginProps = {
  onError: (message: string) => void;
  returnTo: string;
};

export default function Login({ onError, returnTo }: LoginProps) {
  const router = useRouter();
  const submitting = useRef(false);
  const [pending, setPending] = useState(false);
  function getErrorMessage(code?: string) {
    if (!code) {
      return "An error occurred during sign in /up. Please try again.";
    }

    return (
      ERROR_MESSAGES[code as keyof typeof ERROR_MESSAGES] ??
      "Unexpected error occurred. Please try again."
    );
  }
  async function handleSubmit(e: React.SyntheticEvent<HTMLFormElement>) {
    e.preventDefault();
    if (submitting.current) return;

    const formData = new FormData(e.currentTarget);
    const email = formData.get("email") as string;
    const password = formData.get("password") as string;

    submitting.current = true;
    setPending(true);
    let openingMemberPage = false;
    let confirmingSession = false;
    try {
      const result = await authClient.signIn.email({
        email,
        password,
      });

      if (result?.error) {
        if (result.error.code === "EMAIL_NOT_VERIFIED") {
          router.push(verificationPath(returnTo));
          return;
        }

        onError(getErrorMessage(result.error.code));
        return;
      }

      confirmingSession = true;
      const confirmed = await authClient.getSession({
        query: { disableCookieCache: true },
        fetchOptions: { cache: "no-store", timeout: 10000 },
      });
      const user = confirmed.data?.user;
      if (confirmed.error || !user || user.id !== result.data?.user?.id) {
        onError("Could not confirm your sign-in. Please try again.");
        return;
      }
      if (!user.emailVerified) {
        router.push(verificationPath(returnTo));
        return;
      }

      // Start the member page with a fresh client session, not the prior signed-out snapshot.
      window.location.replace(safeMemberReturnTo(returnTo));
      openingMemberPage = true;
    } catch (error) {
      if (!confirmingSession) console.error("Error during sign in:", error);
      onError(confirmingSession ? "Could not confirm your sign-in. Please try again." : "Error during sign in");
    } finally {
      if (!openingMemberPage) {
        submitting.current = false;
        setPending(false);
      }
    }
  }
  return (
    <div className={styles.loginContainer}>
      <p className={styles.title}>Log in to your account to continue.</p>
      <form onSubmit={handleSubmit}>
        <div className={styles.formGroup}>
          <label htmlFor="email">Email</label>
          <input
            type="email"
            id="email"
            name="email"
            placeholder="Email"
            required
          />
        </div>
        <div className={styles.formGroup}>
          <label htmlFor="password">Password</label>
          <input
            type="password"
            id="password"
            name="password"
            placeholder="Password"
            required
          />
        </div>
        <Link href="/forgot-password" className={styles.forgotPassword}>
          Forgot password?
        </Link>
        <button type="submit" disabled={pending}>{pending ? "Signing in…" : "Log In"}</button>
        <div className={`${styles.title} ${styles.highlight}`}>
          Don&apos;t have an account?
          <Link href={authEntryLink("/signup", returnTo)} className={styles.linkText}>
            Sign up
          </Link>
        </div>
      </form>
    </div>
  );
}
