import uuid
from decimal import Decimal
from datetime import datetime, timezone, timedelta
import pytest
from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)

def test_production_modifications_lifecycle():
    # 1. Register User & Household
    uid = uuid.uuid4().hex[:8]
    test_email = f"prabodh_{uid}@example.com"
    test_password = "SecurePassword123!"
    reg_resp = client.post("/api/v1/auth/register", json={
        "email": test_email,
        "full_name": "Prabodh Kumar",
        "password": test_password,
        "household_name": "Kumar Household"
    })
    assert reg_resp.status_code == 201
    token = reg_resp.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # 2. Get Accounts (Cash and Primary Bank Account created with 0.00 opening balance)
    accs = client.get("/api/v1/accounts", headers=headers).json()
    cash_acc = next(a for a in accs if "Cash" in a["name"])
    bank_acc = next(a for a in accs if "Bank" in a["name"])

    # 3. Add Family Members: Prabodh and Priya
    m_prabodh = client.get("/api/v1/members", headers=headers).json()[0] # Self
    m_priya = client.post("/api/v1/members", headers=headers, json={
        "name": "Priya",
        "relationship_label": "Spouse"
    }).json()

    # -------------------------------------------------------------
    # REQUIREMENT 1: Account balance CANNOT be negative
    # -------------------------------------------------------------
    # Trying to spend ₹1,000 from Cash (which has 0.00) MUST fail with 422
    neg_tx_resp = client.post("/api/v1/transactions", headers=headers, json={
        "account_id": cash_acc["id"],
        "transaction_type": "expense",
        "amount": "1000.00",
        "description": "Attempt to overdraft Cash",
        "transaction_date": datetime.now(timezone.utc).isoformat()
    })
    assert neg_tx_resp.status_code == 422
    assert "Account balance cannot be negative" in neg_tx_resp.json()["detail"]

    # Deposit ₹50,000 into Bank Account
    salary_cat = next(c for c in client.get("/api/v1/categories", headers=headers).json() if "Salary" in c["name"])
    client.post("/api/v1/transactions", headers=headers, json={
        "account_id": bank_acc["id"],
        "member_id": m_prabodh["id"],
        "category_id": salary_cat["id"],
        "transaction_type": "income",
        "amount": "50000.00",
        "description": "Monthly Salary Deposit",
        "transaction_date": (datetime.now(timezone.utc) - timedelta(days=5)).isoformat()
    })

    # Bank balance is now 50,000
    acc_check = client.get("/api/v1/accounts", headers=headers).json()
    bank_updated = next(a for a in acc_check if a["id"] == bank_acc["id"])
    assert Decimal(str(bank_updated["current_balance"])) == Decimal("50000.00")

    # -------------------------------------------------------------
    # REQUIREMENT 2: Fund transfer between accounts
    # -------------------------------------------------------------
    # Attempting to transfer ₹60,000 from Bank (only has 50,000) MUST fail with 422
    fail_transfer = client.post("/api/v1/accounts/transfer", headers=headers, json={
        "from_account_id": bank_acc["id"],
        "to_account_id": cash_acc["id"],
        "amount": "60000.00",
        "description": "ATM cash withdrawal",
        "transaction_date": (datetime.now(timezone.utc) - timedelta(days=4)).isoformat()
    })
    assert fail_transfer.status_code == 422
    assert "Insufficient balance" in fail_transfer.json()["detail"]

    # Valid Transfer: ₹15,000 from Bank to Cash
    success_transfer = client.post("/api/v1/accounts/transfer", headers=headers, json={
        "from_account_id": bank_acc["id"],
        "to_account_id": cash_acc["id"],
        "amount": "15000.00",
        "description": "ATM cash withdrawal",
        "transaction_date": (datetime.now(timezone.utc) - timedelta(days=4)).isoformat()
    })
    assert success_transfer.status_code == 201
    transfer_data = success_transfer.json()
    assert Decimal(str(transfer_data["from_account_balance"])) == Decimal("35000.00") # 50000 - 15000
    assert Decimal(str(transfer_data["to_account_balance"])) == Decimal("15000.00") # 0 + 15000

    # -------------------------------------------------------------
    # REQUIREMENT 3: Prabodh lends to Avimanyu -> debited, returned -> credited to Prabodh or Priya
    # -------------------------------------------------------------
    # Prabodh gives a loan of ₹10,000 to Avimanyu from Bank Account
    loan_resp = client.post("/api/v1/loans", headers=headers, json={
        "person_name": "Avimanyu",
        "loan_type": "lent",
        "principal_amount": "10000.00",
        "account_id": bank_acc["id"],
        "member_id": m_prabodh["id"],
        "description": "Friend emergency loan"
    })
    assert loan_resp.status_code == 201
    loan = loan_resp.json()
    assert Decimal(str(loan["remaining_amount"])) == Decimal("10000.00")

    # Bank balance was 35,000, now should be debited by 10,000 -> 25,000!
    acc_check2 = client.get("/api/v1/accounts", headers=headers).json()
    bank_after_loan = next(a for a in acc_check2 if a["id"] == bank_acc["id"])
    assert Decimal(str(bank_after_loan["current_balance"])) == Decimal("25000.00")

    # Avimanyu returns ₹6,000, credited to Priya's Cash account as per choice!
    repay_resp = client.post(f"/api/v1/loans/{loan['id']}/repayment", headers=headers, json={
        "amount": "6000.00",
        "account_id": cash_acc["id"], # Deposited into Cash
        "member_id": m_priya["id"],  # Credited to Priya
        "notes": "Avimanyu UPI transfer to Priya"
    })
    assert repay_resp.status_code == 200
    repay_data = repay_resp.json()
    assert Decimal(str(repay_data["remaining_amount"])) == Decimal("4000.00") # 10000 - 6000

    # Cash account had 15,000, now should be credited by 6,000 -> 21,000!
    acc_check3 = client.get("/api/v1/accounts", headers=headers).json()
    cash_after_repay = next(a for a in acc_check3 if a["id"] == cash_acc["id"])
    assert Decimal(str(cash_after_repay["current_balance"])) == Decimal("21000.00")

    # -------------------------------------------------------------
    # REQUIREMENT 4: Bank Statement / Ledger with Available Balance & Date Range
    # -------------------------------------------------------------
    from_date = (datetime.now(timezone.utc) - timedelta(days=7)).strftime("%Y-%m-%d")
    to_date = (datetime.now(timezone.utc) + timedelta(days=1)).strftime("%Y-%m-%d")

    # Get statement for Bank Account
    bank_stmt_resp = client.get(f"/api/v1/accounts/{bank_acc['id']}/statement?from_date={from_date}&to_date={to_date}", headers=headers)
    assert bank_stmt_resp.status_code == 200
    stmt = bank_stmt_resp.json()
    assert stmt["account_name"] == bank_acc["name"]
    assert Decimal(str(stmt["opening_balance"])) == Decimal("0.00")
    assert Decimal(str(stmt["total_credits"])) == Decimal("50000.00") # Salary deposit
    assert Decimal(str(stmt["total_debits"])) == Decimal("25000.00") # 15000 transfer out + 10000 loan lent
    assert Decimal(str(stmt["closing_balance"])) == Decimal("25000.00")
    assert len(stmt["entries"]) == 3

    # Check chronological running balance on Bank Statement
    entries = stmt["entries"]
    # 1. Salary Deposit (+50,000 -> balance 50,000)
    assert entries[0]["entry_type"] == "credit"
    assert Decimal(str(entries[0]["running_balance"])) == Decimal("50000.00")
    # 2. Transfer Out (-15,000 -> balance 35,000)
    assert entries[1]["entry_type"] == "debit"
    assert Decimal(str(entries[1]["running_balance"])) == Decimal("35000.00")
    # 3. Loan Lent (-10,000 -> balance 25,000)
    assert entries[2]["entry_type"] == "debit"
    assert Decimal(str(entries[2]["running_balance"])) == Decimal("25000.00")

    # Test statement CSV export
    stmt_csv = client.get(f"/api/v1/accounts/{bank_acc['id']}/statement/export/csv?from_date={from_date}&to_date={to_date}", headers=headers)
    assert stmt_csv.status_code == 200
    assert "text/csv" in stmt_csv.headers["content-type"]
    assert "Available Balance" in stmt_csv.text

def test_family_member_accounts_auth_and_admin_controls():
    uid = uuid.uuid4().hex[:8]
    admin_email = f"admin_{uid}@example.com"
    admin_pass = "AdminPass123!"

    # 1. Register Admin
    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "Prabodh Admin",
        "password": admin_pass,
        "household_name": "Rana Family"
    })
    assert reg.status_code == 201
    admin_token = reg.json()["access_token"]
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # Verify admin role
    me_resp = client.get("/api/v1/auth/me", headers=admin_headers)
    assert me_resp.status_code == 200
    me_data = me_resp.json()
    assert me_data["role"] == "admin"
    assert me_data["household_name"] == "Rana Family"

    # 2. Admin adds family member Avimanyu with email, password, and initial account
    avi_email = f"avimanyu_{uid}@example.com"
    avi_pass = "AviInitialPass123!"
    add_member_resp = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Avimanyu",
        "relationship_label": "Son",
        "email": avi_email,
        "role": "member",
        "initial_password": avi_pass,
        "initial_account_name": "Avimanyu SBI Savings",
        "initial_account_type": "bank",
        "initial_account_balance": "25000.00"
    })
    assert add_member_resp.status_code == 201
    avi_member = add_member_resp.json()
    assert avi_member["email"] == avi_email
    assert avi_member["role"] == "member"
    assert avi_member["account_count"] == 1
    assert Decimal(str(avi_member["total_balance"])) == Decimal("25000.00")

    # 3. Avimanyu signs in directly using his email and initial password!
    login_resp = client.post("/api/v1/auth/login", json={
        "email": avi_email,
        "password": avi_pass
    })
    assert login_resp.status_code == 200
    avi_token = login_resp.json()["access_token"]
    avi_headers = {"Authorization": f"Bearer {avi_token}"}

    # Avimanyu can access the family household data
    avi_me = client.get("/api/v1/auth/me", headers=avi_headers).json()
    assert avi_me["role"] == "member"
    assert avi_me["household_id"] == me_data["household_id"]

    # Member cannot do admin actions (like resetting other member passwords)
    forbidden_resp = client.post(f"/api/v1/members/{avi_member['id']}/reset-password", headers=avi_headers, json={
        "new_password": "HackerPassword!"
    })
    assert forbidden_resp.status_code == 403

    # 4. Admin resets Avimanyu's password without touching DB
    new_avi_pass = "AviNewSecretPass789!"
    reset_resp = client.post(f"/api/v1/members/{avi_member['id']}/reset-password", headers=admin_headers, json={
        "new_password": new_avi_pass
    })
    assert reset_resp.status_code == 200

    # Old password no longer works
    fail_login = client.post("/api/v1/auth/login", json={
        "email": avi_email,
        "password": avi_pass
    })
    assert fail_login.status_code == 401

    # New password works perfectly
    new_login = client.post("/api/v1/auth/login", json={
        "email": avi_email,
        "password": new_avi_pass
    })
    assert new_login.status_code == 200

    # 5. Combined Balance & Individual Balance in Dashboard
    summary_resp = client.get("/api/v1/dashboard/summary", headers=admin_headers)
    assert summary_resp.status_code == 200
    summary = summary_resp.json()

    # Avimanyu has 25,000, Cash and Primary Bank have 0.00 -> Combined Balance is at least 25,000.00
    assert Decimal(str(summary["combined_balance"])) >= Decimal("25000.00")
    assert len(summary["member_balances"]) >= 2 # Prabodh + Avimanyu

    avi_bal = next(m for m in summary["member_balances"] if m["member_id"] == avi_member["id"])
    assert Decimal(str(avi_bal["total_balance"])) == Decimal("25000.00")
    assert avi_bal["accounts"][0]["name"] == "Avimanyu SBI Savings"
    assert Decimal(str(avi_bal["accounts"][0]["current_balance"])) == Decimal("25000.00")

    # 6. Admin Household update & Audit Logs
    up_h = client.put("/api/v1/admin/household", headers=admin_headers, json={
        "name": "Rana Royal Family",
        "currency": "INR"
    })
    assert up_h.status_code == 200
    assert up_h.json()["name"] == "Rana Royal Family"

    audit_logs = client.get("/api/v1/admin/audit-logs", headers=admin_headers)
    assert audit_logs.status_code == 200
    assert len(audit_logs.json()) >= 2


def test_mandatory_password_change_and_opening_balance_update():
    admin_email = f"admin_pw_{uuid.uuid4().hex[:6]}@family.org"
    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "Admin Tester",
        "password": "AdminPassword123!",
        "household_name": "Test Household"
    })
    assert reg.status_code == 201
    admin_token = reg.json()["access_token"]
    assert reg.json()["must_change_password"] is False
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # 1. Create Account with 0.00 opening balance
    acc_res = client.post("/api/v1/accounts", headers=admin_headers, json={
        "name": "Sanjukta SBI 7378",
        "account_type": "bank",
        "opening_balance": "0.00"
    })
    assert acc_res.status_code == 201
    acc_id = acc_res.json()["id"]
    assert Decimal(str(acc_res.json()["opening_balance"])) == Decimal("0.00")
    assert Decimal(str(acc_res.json()["current_balance"])) == Decimal("0.00")

    # 2. Update opening balance using PUT
    up_put = client.put(f"/api/v1/accounts/{acc_id}", headers=admin_headers, json={
        "opening_balance": "35000.00"
    })
    assert up_put.status_code == 200
    assert Decimal(str(up_put.json()["opening_balance"])) == Decimal("35000.00")
    assert Decimal(str(up_put.json()["current_balance"])) == Decimal("35000.00")

    # 3. Update opening balance using PATCH
    up_patch = client.patch(f"/api/v1/accounts/{acc_id}", headers=admin_headers, json={
        "opening_balance": "42000.00"
    })
    assert up_patch.status_code == 200
    assert Decimal(str(up_patch.json()["opening_balance"])) == Decimal("42000.00")
    assert Decimal(str(up_patch.json()["current_balance"])) == Decimal("42000.00")

    # 4. Admin adds family member with temporary initial password
    sanjukta_email = f"sanjukta_{uuid.uuid4().hex[:6]}@family.org"
    temp_pass = "TempPassword123!"
    add_mem = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Sanjukta",
        "relationship_label": "Wife",
        "email": sanjukta_email,
        "role": "member",
        "initial_password": temp_pass
    })
    assert add_mem.status_code == 201

    # 5. Sanjukta logs in with temporary password -> must_change_password is True
    sanjukta_login = client.post("/api/v1/auth/login", json={
        "email": sanjukta_email,
        "password": temp_pass
    })
    assert sanjukta_login.status_code == 200
    assert sanjukta_login.json()["must_change_password"] is True
    sanjukta_token = sanjukta_login.json()["access_token"]
    sanjukta_headers = {"Authorization": f"Bearer {sanjukta_token}"}

    # Verify /auth/me returns must_change_password: True
    me_resp = client.get("/api/v1/auth/me", headers=sanjukta_headers)
    assert me_resp.status_code == 200
    assert me_resp.json()["must_change_password"] is True

    # 6. Sanjukta changes password to new secure password
    new_pass = "SanjuktaSecure789!"
    change_resp = client.post("/api/v1/auth/change-password", headers=sanjukta_headers, json={
        "new_password": new_pass
    })
    assert change_resp.status_code == 200

    # Verify /auth/me now returns must_change_password: False
    me_after = client.get("/api/v1/auth/me", headers=sanjukta_headers)
    assert me_after.status_code == 200
    assert me_after.json()["must_change_password"] is False

    # 7. Old password no longer works
    old_fail = client.post("/api/v1/auth/login", json={
        "email": sanjukta_email,
        "password": temp_pass
    })
    assert old_fail.status_code == 401

    # 8. New password logs in with must_change_password: False
    login_new = client.post("/api/v1/auth/login", json={
        "email": sanjukta_email,
        "password": new_pass
    })
    assert login_new.status_code == 200
    assert login_new.json()["must_change_password"] is False

    # 9. Admin resets Sanjukta password -> sets must_change_password back to True
    reset_temp = "AnotherTempPass999!"
    reset_resp = client.post(f"/api/v1/members/{add_mem.json()['id']}/reset-password", headers=admin_headers, json={
        "new_password": reset_temp
    })
    assert reset_resp.status_code == 200

    login_after_reset = client.post("/api/v1/auth/login", json={
        "email": sanjukta_email,
        "password": reset_temp
    })
    assert login_after_reset.status_code == 200
    assert login_after_reset.json()["must_change_password"] is True


def test_family_transfer_and_loan_calendar_date():
    admin_email = f"admin_tf_{uuid.uuid4().hex[:6]}@family.org"
    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "Prabodh Family Admin",
        "password": "AdminPassword123!",
        "household_name": "Rana Family"
    })
    assert reg.status_code == 201
    admin_token = reg.json()["access_token"]
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # 1. Add Family Members: Prabodh (Self created) & Sanjukta
    sanjukta_res = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Sanjukta",
        "relationship_label": "Wife",
        "email": f"sanjukta_{uuid.uuid4().hex[:6]}@family.org",
        "role": "member",
        "initial_password": "SecurePassword123!"
    })
    assert sanjukta_res.status_code == 201
    sanjukta_id = sanjukta_res.json()["id"]

    # 2. Get Prabodh's Bank Account & Sanjukta's Bank Account
    accounts = client.get("/api/v1/accounts", headers=admin_headers).json()
    prabodh_bank = next(a for a in accounts if "Bank" in a["name"])

    # Give Prabodh Bank opening balance 50,000
    client.put(f"/api/v1/accounts/{prabodh_bank['id']}", headers=admin_headers, json={
        "opening_balance": "50000.00"
    })

    # Create Sanjukta SBI Account with 0.00 opening balance
    sanjukta_acc_res = client.post("/api/v1/accounts", headers=admin_headers, json={
        "name": "Sanjukta SBI 7378",
        "account_type": "bank",
        "opening_balance": "0.00",
        "member_id": sanjukta_id
    })
    assert sanjukta_acc_res.status_code == 201
    sanjukta_acc_id = sanjukta_acc_res.json()["id"]

    # 3. Fund transfer from Prabodh's Bank to Sanjukta's SBI (within family members)
    tf_res = client.post("/api/v1/accounts/transfer", headers=admin_headers, json={
        "from_account_id": prabodh_bank["id"],
        "to_account_id": sanjukta_acc_id,
        "amount": "15000.00",
        "description": "Monthly family allowance to Sanjukta",
        "transaction_date": datetime.now(timezone.utc).isoformat()
    })
    assert tf_res.status_code == 201
    assert Decimal(str(tf_res.json()["from_account_balance"])) == Decimal("35000.00")
    assert Decimal(str(tf_res.json()["to_account_balance"])) == Decimal("15000.00")

    # Verify transactions show member linkage
    txs = client.get(f"/api/v1/transactions?account_id={sanjukta_acc_id}", headers=admin_headers).json()
    assert len(txs) == 1
    assert txs[0]["member_id"] == sanjukta_id
    assert txs[0]["direction"] == "in"

    # 4. Create Loan with an explicit calendar date (e.g., 2026-11-10)
    loan_date_str = "2026-11-10T10:00:00Z"
    loan_res = client.post("/api/v1/loans", headers=admin_headers, json={
        "person_name": "Avimanyu",
        "loan_type": "lent",
        "principal_amount": "10000.00",
        "account_id": prabodh_bank["id"],
        "member_id": None,
        "loan_date": loan_date_str,
        "description": "Emergency medical loan"
    })
    assert loan_res.status_code == 201
    loan_data = loan_res.json()
    assert "2026-11-10" in loan_data["loan_date"]
    assert Decimal(str(loan_data["principal_amount"])) == Decimal("10000.00")
    assert Decimal(str(loan_data["remaining_amount"])) == Decimal("10000.00")

    # Check that loans list returns the loan_date
    all_loans = client.get("/api/v1/loans", headers=admin_headers).json()
    matching_loan = next(l for l in all_loans if l["id"] == loan_data["id"])
    assert "2026-11-10" in matching_loan["loan_date"]

    # 5. Loan Repayment with repayment date (e.g., 2026-11-15) credited to Sanjukta SBI
    repay_date_str = "2026-11-15T15:30:00Z"
    repay_res = client.post(f"/api/v1/loans/{loan_data['id']}/repayment", headers=admin_headers, json={
        "amount": "4000.00",
        "account_id": sanjukta_acc_id,
        "member_id": sanjukta_id,
        "repayment_date": repay_date_str,
        "notes": "Part 1 repayment from Avimanyu"
    })
    assert repay_res.status_code == 200
    assert Decimal(str(repay_res.json()["repaid_amount"])) == Decimal("4000.00")
    assert Decimal(str(repay_res.json()["remaining_amount"])) == Decimal("6000.00")

    # Sanjukta SBI balance should now be 15,000 + 4,000 = 19,000
    sanjukta_acc_check = client.get("/api/v1/accounts", headers=admin_headers).json()
    sanjukta_updated = next(a for a in sanjukta_acc_check if a["id"] == sanjukta_acc_id)
    assert Decimal(str(sanjukta_updated["current_balance"])) == Decimal("19000.00")


def test_forgot_password_email_otp_flow(monkeypatch):
    # 1. Unknown email rejected cleanly
    unknown_resp = client.post("/api/v1/auth/forgot-password", json={
        "email": f"nobody_{uuid.uuid4().hex[:6]}@example.com"
    })
    assert unknown_resp.status_code == 404

    # 2. Register a household admin and add an invited member (email only, no password)
    admin_email = f"otp_admin_{uuid.uuid4().hex[:6]}@family.org"
    orig_pass = "InitialAdmin123!"
    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "OTP Admin",
        "password": orig_pass,
        "household_name": "OTP Household"
    })
    assert reg.status_code == 201
    admin_headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    invited_email = f"otp_member_{uuid.uuid4().hex[:6]}@family.org"
    mem_res = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Invited Relative",
        "relationship_label": "Brother",
        "email": invited_email,
        "role": "member"
    })
    assert mem_res.status_code == 201

    # 3. Request OTP for admin in development fallback mode
    fp_res = client.post("/api/v1/auth/forgot-password", json={"email": admin_email})
    assert fp_res.status_code == 200
    fp_data = fp_res.json()
    assert fp_data["delivery_mode"] == "dev_fallback"
    otp_code = fp_data["dev_otp"]
    assert otp_code and len(otp_code) == 6 and otp_code.isdigit()

    # Wrong OTP decrements remaining attempts
    wrong_otp = "000000" if otp_code != "000000" else "111111"
    bad_verify = client.post("/api/v1/auth/verify-reset-otp", json={
        "email": admin_email,
        "otp": wrong_otp
    })
    assert bad_verify.status_code == 400
    assert "attempt(s) remaining" in bad_verify.json()["detail"]

    # Valid OTP verifies
    good_verify = client.post("/api/v1/auth/verify-reset-otp", json={
        "email": admin_email,
        "otp": otp_code
    })
    assert good_verify.status_code == 200
    assert good_verify.json()["valid"] is True

    # Reset password using OTP and obtain access token immediately
    new_pass = "RecoveredAdmin999!"
    reset_res = client.post("/api/v1/auth/reset-password-otp", json={
        "email": admin_email,
        "otp": otp_code,
        "new_password": new_pass
    })
    assert reset_res.status_code == 200
    assert reset_res.json()["access_token"]
    assert reset_res.json()["must_change_password"] is False

    # Reusing the same OTP fails (single-use)
    reuse_res = client.post("/api/v1/auth/reset-password-otp", json={
        "email": admin_email,
        "otp": otp_code,
        "new_password": "AnotherPassword123!"
    })
    assert reuse_res.status_code == 400

    # Old password rejected, new password accepted
    assert client.post("/api/v1/auth/login", json={"email": admin_email, "password": orig_pass}).status_code == 401
    assert client.post("/api/v1/auth/login", json={"email": admin_email, "password": new_pass}).status_code == 200

    # 4. Lockout after 5 wrong OTP attempts
    fp_lock = client.post("/api/v1/auth/forgot-password", json={"email": admin_email})
    assert fp_lock.status_code == 200
    lock_otp = fp_lock.json()["dev_otp"]
    bad_guess = "000000" if lock_otp != "000000" else "999999"
    for idx in range(4):
        r = client.post("/api/v1/auth/verify-reset-otp", json={"email": admin_email, "otp": bad_guess})
        assert r.status_code == 400
    fifth = client.post("/api/v1/auth/verify-reset-otp", json={"email": admin_email, "otp": bad_guess})
    assert fifth.status_code == 429

    # 5. Production mode: mocked SMTP hides dev_otp; unconfigured returns 503
    from app.core import config as app_config
    from app.api import routes as app_routes
    monkeypatch.setattr(app_config.settings, "environment", "production")

    prod_unconf = client.post("/api/v1/auth/forgot-password", json={"email": invited_email})
    assert prod_unconf.status_code == 503

    captured = {}
    def fake_send_otp(to_email: str, full_name: str, code: str):
        captured["email"] = to_email
        captured["otp"] = code
        return True, "smtp", None

    monkeypatch.setattr(app_routes, "send_otp_email", fake_send_otp)
    prod_ok = client.post("/api/v1/auth/forgot-password", json={"email": invited_email})
    assert prod_ok.status_code == 200
    prod_data = prod_ok.json()
    assert prod_data["delivery_mode"] == "smtp"
    assert prod_data["dev_otp"] is None
    assert captured["email"] == invited_email

    # Invited member without prior password completes activation via OTP
    mem_reset = client.post("/api/v1/auth/reset-password-otp", json={
        "email": invited_email,
        "otp": captured["otp"],
        "new_password": "MemberOtpPass123!"
    })
    assert mem_reset.status_code == 200
    assert mem_reset.json()["access_token"]
    assert client.post("/api/v1/auth/login", json={"email": invited_email, "password": "MemberOtpPass123!"}).status_code == 200


def test_sekura_category_and_admin_backup_reset_restore():
    admin_email = f"admin_rst_{uuid.uuid4().hex[:6]}@family.org"
    admin_pass = "AdminResetPass123!"
    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "Sekura Admin",
        "password": admin_pass,
        "household_name": "Sekura Household"
    })
    assert reg.status_code == 201
    admin_headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    # 1. Verify "Office (Sekura)" exists for both expense and income
    cats = client.get("/api/v1/categories", headers=admin_headers).json()
    sekura_cats = [c for c in cats if c["name"] == "Office (Sekura)"]
    assert {c["transaction_type"] for c in sekura_cats} == {"expense", "income"}
    sekura_expense_cat = next(c for c in sekura_cats if c["transaction_type"] == "expense")

    # Idempotent custom category creation
    custom_1 = client.post("/api/v1/categories", headers=admin_headers, json={
        "name": "Office Travel",
        "transaction_type": "expense"
    })
    assert custom_1.status_code == 201
    custom_2 = client.post("/api/v1/categories", headers=admin_headers, json={
        "name": "office travel",
        "transaction_type": "expense"
    })
    assert custom_2.status_code == 201
    assert custom_1.json()["id"] == custom_2.json()["id"]

    # 2. Populate accounts, members, transactions, budgets, goals, and loans
    accs = client.get("/api/v1/accounts", headers=admin_headers).json()
    bank_acc = next(a for a in accs if "Bank" in a["name"])
    client.put(f"/api/v1/accounts/{bank_acc['id']}", headers=admin_headers, json={"opening_balance": "20000.00"})

    mem_email = f"mem_rst_{uuid.uuid4().hex[:6]}@family.org"
    mem_pass = "MemberPass123!"
    mem_res = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Test Member",
        "relationship_label": "Sibling",
        "email": mem_email,
        "role": "member",
        "initial_password": mem_pass
    })
    assert mem_res.status_code == 201
    mem_token = client.post("/api/v1/auth/login", json={"email": mem_email, "password": mem_pass}).json()["access_token"]
    mem_headers = {"Authorization": f"Bearer {mem_token}"}

    tx_res = client.post("/api/v1/transactions", headers=admin_headers, json={
        "account_id": bank_acc["id"],
        "category_id": sekura_expense_cat["id"],
        "transaction_type": "expense",
        "amount": "1500.00",
        "description": "Sekura office supplies",
        "transaction_date": datetime.now(timezone.utc).isoformat()
    })
    assert tx_res.status_code == 201
    assert tx_res.json()["category_name"] == "Office (Sekura)"

    client.post("/api/v1/budgets", headers=admin_headers, json={
        "name": "Sekura Budget",
        "category_id": sekura_expense_cat["id"],
        "monthly_limit": "5000.00"
    })
    client.post("/api/v1/savings-goals", headers=admin_headers, json={
        "name": "Emergency Reserve",
        "target_amount": "50000.00",
        "current_amount": "10000.00"
    })
    client.post("/api/v1/loans", headers=admin_headers, json={
        "person_name": "Colleague",
        "loan_type": "lent",
        "principal_amount": "2000.00",
        "account_id": bank_acc["id"]
    })

    # Non-admin member cannot export backup or reset DB
    assert client.get("/api/v1/admin/backup", headers=mem_headers).status_code == 403
    assert client.post("/api/v1/admin/reset-database", headers=mem_headers, json={
        "reset_scope": "transactions_only",
        "confirm_text": "RESET",
        "admin_password": mem_pass,
        "create_backup": True
    }).status_code == 403

    # 3. Export Backup as Admin
    bk_resp = client.get("/api/v1/admin/backup", headers=admin_headers)
    assert bk_resp.status_code == 200
    assert "attachment;" in bk_resp.headers["content-disposition"]
    backup_json = bk_resp.json()
    assert len(backup_json["transactions"]) >= 2
    assert len(backup_json["accounts"]) == 2
    assert len(backup_json["members"]) == 2

    # Wrong confirm / wrong password rejected
    assert client.post("/api/v1/admin/reset-database", headers=admin_headers, json={
        "reset_scope": "transactions_only",
        "confirm_text": "WRONG",
        "admin_password": admin_pass,
        "create_backup": True
    }).status_code == 400
    assert client.post("/api/v1/admin/reset-database", headers=admin_headers, json={
        "reset_scope": "transactions_only",
        "confirm_text": "RESET",
        "admin_password": "WrongPassword!",
        "create_backup": True
    }).status_code == 401

    # 4. Soft Reset (transactions_only) with automatic backup
    soft_reset = client.post("/api/v1/admin/reset-database", headers=admin_headers, json={
        "reset_scope": "transactions_only",
        "confirm_text": "RESET",
        "admin_password": admin_pass,
        "create_backup": True
    })
    assert soft_reset.status_code == 200
    soft_data = soft_reset.json()
    assert soft_data["backup"] is not None
    assert len(client.get("/api/v1/transactions", headers=admin_headers).json()) == 0
    assert len(client.get("/api/v1/loans", headers=admin_headers).json()) == 0
    assert len(client.get("/api/v1/budgets", headers=admin_headers).json()) == 0
    assert len(client.get("/api/v1/savings-goals", headers=admin_headers).json()) == 0
    zero_accs = client.get("/api/v1/accounts", headers=admin_headers).json()
    assert len(zero_accs) == 2
    assert all(Decimal(str(a["current_balance"])) == Decimal("0.00") for a in zero_accs)

    # 5. Restore from Backup
    restore_res = client.post("/api/v1/admin/restore-backup", headers=admin_headers, json={
        "backup": soft_data["backup"],
        "replace_existing": True
    })
    assert restore_res.status_code == 200
    restored_accs = client.get("/api/v1/accounts", headers=admin_headers).json()
    restored_bank = next(a for a in restored_accs if "Bank" in a["name"])
    # 20000 - 1500 - 2000 = 16500
    assert Decimal(str(restored_bank["current_balance"])) == Decimal("16500.00")
    assert len(client.get("/api/v1/transactions", headers=admin_headers).json()) >= 2

    # 6. Full Household Factory Reset
    full_reset = client.post("/api/v1/admin/reset-database", headers=admin_headers, json={
        "reset_scope": "full_household",
        "confirm_text": "RESET",
        "admin_password": admin_pass,
        "create_backup": True
    })
    assert full_reset.status_code == 200
    assert full_reset.json()["backup"] is not None
    assert len(client.get("/api/v1/members", headers=admin_headers).json()) == 1
    fresh_accs = client.get("/api/v1/accounts", headers=admin_headers).json()
    assert len(fresh_accs) == 2
    assert all(Decimal(str(a["current_balance"])) == Decimal("0.00") for a in fresh_accs)
    fresh_cats = client.get("/api/v1/categories", headers=admin_headers).json()
    assert any(c["name"] == "Office (Sekura)" for c in fresh_cats)
    # Non-owner member login is removed on full reset
    assert client.post("/api/v1/auth/login", json={"email": mem_email, "password": mem_pass}).status_code == 401


def test_multi_family_member_assignment():
    # 1. Register Primary Family Admin
    admin_email = f"mf_admin_{uuid.uuid4().hex[:6]}@family.org"
    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "Multi Family Admin",
        "password": "AdminPassword123!",
        "household_name": "Primary Rana Family"
    })
    assert reg.status_code == 201
    admin_headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    # Register an outsider admin to verify tenant isolation
    outsider_reg = client.post("/api/v1/auth/register", json={
        "email": f"outsider_{uuid.uuid4().hex[:6]}@family.org",
        "full_name": "Outsider Admin",
        "password": "OutsiderPass123!",
        "household_name": "Outsider Family"
    })
    assert outsider_reg.status_code == 201
    outsider_headers = {"Authorization": f"Bearer {outsider_reg.json()['access_token']}"}

    # 2. Admin creates a second family
    fam2_res = client.post("/api/v1/admin/families", headers=admin_headers, json={
        "name": "Parents Branch Family",
        "currency": "INR",
        "switch_to": False
    })
    assert fam2_res.status_code == 201
    fam2 = fam2_res.json()
    assert fam2["name"] == "Parents Branch Family"
    assert fam2["is_active_workspace"] is False

    fams = client.get("/api/v1/families", headers=admin_headers).json()
    assert len(fams) == 2

    # 3. Outsider cannot add member into Admin's second family
    bad_cross = client.post("/api/v1/members", headers=outsider_headers, json={
        "name": "Intruder",
        "relationship_label": "Other",
        "household_id": fam2["id"]
    })
    assert bad_cross.status_code == 403

    # 4. Admin saves a new family member + account directly into Parents Branch Family
    parent_email = f"parent_{uuid.uuid4().hex[:6]}@family.org"
    add_res = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Father Rana",
        "relationship_label": "Parent",
        "email": parent_email,
        "role": "member",
        "household_id": fam2["id"],
        "initial_password": "TempParentPass123!",
        "initial_account_name": "Father SBI Pension",
        "initial_account_type": "bank",
        "initial_account_balance": "45000.00"
    })
    assert add_res.status_code == 201
    added = add_res.json()
    assert added["household_id"] == fam2["id"]
    assert added["household_name"] == "Parents Branch Family"
    assert added["account_count"] == 1
    assert Decimal(str(added["total_balance"])) == Decimal("45000.00")

    # Primary family should still have only the original admin member
    fam1_members = client.get("/api/v1/members", headers=admin_headers).json()
    assert all(m["id"] != added["id"] for m in fam1_members)

    # 5. Switch Admin workspace to Parents Branch Family and verify member & account
    sw = client.post("/api/v1/admin/switch-family", headers=admin_headers, json={"household_id": fam2["id"]})
    assert sw.status_code == 200
    assert sw.json()["household_name"] == "Parents Branch Family"

    me_res = client.get("/api/v1/auth/me", headers=admin_headers)
    assert me_res.status_code == 200
    assert me_res.json()["household_name"] == "Parents Branch Family"

    fam2_members = client.get("/api/v1/members", headers=admin_headers).json()
    assert any(m["name"] == "Father Rana" and m["email"] == parent_email for m in fam2_members)
    fam2_accounts = client.get("/api/v1/accounts", headers=admin_headers).json()
    father_acc = next(a for a in fam2_accounts if a["name"] == "Father SBI Pension")
    assert Decimal(str(father_acc["current_balance"])) == Decimal("45000.00")


def test_app_version_check_and_mandatory_update():
    uid = uuid.uuid4().hex[:8]
    admin_email = f"release_admin_{uid}@example.com"
    member_email = f"release_member_{uid}@example.com"
    pwd = "ReleasePass123!"

    reg = client.post("/api/v1/auth/register", json={
        "email": admin_email,
        "full_name": "Release Admin",
        "password": pwd,
        "household_name": "Release Family",
    })
    assert reg.status_code == 201
    admin_headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    # Member without admin role cannot publish releases
    m_res = client.post("/api/v1/members", headers=admin_headers, json={
        "name": "Regular Relative",
        "relationship_label": "Sibling",
        "email": member_email,
        "role": "member",
        "initial_password": pwd,
    })
    assert m_res.status_code == 201
    m_login = client.post("/api/v1/auth/login", json={"email": member_email, "password": pwd})
    assert m_login.status_code == 200
    member_headers = {"Authorization": f"Bearer {m_login.json()['access_token']}"}

    forbidden_pub = client.post("/api/v1/admin/app-releases", headers=member_headers, json={
        "platform": "android",
        "version_code": 9901,
        "version_name": "99.0.1",
        "min_supported_version_code": 9901,
        "is_mandatory": True,
        "download_url": "https://example.com/app-v99.apk",
    })
    assert forbidden_pub.status_code == 403

    published_id = None
    try:
        pub = client.post("/api/v1/admin/app-releases", headers=admin_headers, json={
            "platform": "android",
            "version_code": 9901,
            "version_name": "99.0.1",
            "min_supported_version_code": 9901,
            "is_mandatory": True,
            "download_url": "https://example.com/app-v99.apk",
            "release_notes": "Mandatory update test",
        })
        assert pub.status_code == 201
        published_id = pub.json()["id"]

        # Public version check endpoint detects force update for old code=1
        chk_old = client.get("/api/v1/app/version-check?platform=android&current_version_code=1")
        assert chk_old.status_code == 200
        chk_old_json = chk_old.json()
        assert chk_old_json["update_available"] is True
        assert chk_old_json["force_update"] is True
        assert chk_old_json["latest_version_code"] == 9901

        # Current code=9901 passes cleanly
        chk_new = client.get("/api/v1/app/version-check?platform=android&current_version_code=9901")
        assert chk_new.status_code == 200
        assert chk_new.json()["force_update"] is False

        # Android client on old build is blocked with HTTP 426 Upgrade Required
        blocked = client.get("/api/v1/accounts", headers={
            **admin_headers,
            "X-App-Platform": "android",
            "X-App-Version-Code": "1",
        })
        assert blocked.status_code == 426
        assert blocked.json()["update_info"]["force_update"] is True

        # Android client on latest build passes cleanly
        allowed = client.get("/api/v1/accounts", headers={
            **admin_headers,
            "X-App-Platform": "android",
            "X-App-Version-Code": "9901",
        })
        assert allowed.status_code == 200

        # Web clients without X-App-Platform remain unblocked
        web_ok = client.get("/api/v1/accounts", headers=admin_headers)
        assert web_ok.status_code == 200
    finally:
        if published_id:
            del_res = client.delete(f"/api/v1/admin/app-releases/{published_id}", headers=admin_headers)
            assert del_res.status_code == 204


def test_batch_transaction_import():
    uid = uuid.uuid4().hex[:8]
    email = f"batch_{uid}@example.com"
    pwd = "BatchPass123!"

    reg = client.post("/api/v1/auth/register", json={
        "email": email,
        "full_name": "Batch Tester",
        "password": pwd,
        "household_name": "Batch Family",
    })
    assert reg.status_code == 201
    headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    accs = client.get("/api/v1/accounts", headers=headers).json()
    bank_acc = next(a for a in accs if a["account_type"] == "bank")
    upd = client.put(f"/api/v1/accounts/{bank_acc['id']}", headers=headers, json={
        "name": bank_acc["name"],
        "account_type": "bank",
        "opening_balance": "500.00",
    })
    assert upd.status_code == 200

    # Atomic rollback test: if any row makes balance negative chronologically, batch rejects with 422 and inserts 0 rows
    bad_batch = client.post("/api/v1/transactions/batch", headers=headers, json={
        "items": [
            {
                "account_id": bank_acc["id"],
                "transaction_type": "income",
                "amount": "200.00",
                "description": "Small Credit",
                "transaction_date": "2026-12-21T10:00:00+00:00",
            },
            {
                "account_id": bank_acc["id"],
                "transaction_type": "expense",
                "amount": "900.00",
                "description": "Overdraft Before Next Credit",
                "transaction_date": "2026-12-19T12:00:00+00:00",
            },
        ]
    })
    assert bad_batch.status_code == 422
    accs_after_fail = client.get("/api/v1/accounts", headers=headers).json()
    assert Decimal(str(next(a for a in accs_after_fail if a["id"] == bank_acc["id"])["current_balance"])) == Decimal("500.00")

    # Valid multi-date PhonePe-like batch
    good_batch = client.post("/api/v1/transactions/batch", headers=headers, json={
        "items": [
            {
                "account_id": bank_acc["id"],
                "transaction_type": "expense",
                "amount": "40.00",
                "description": "Paid to MAHIGUN NISA",
                "transaction_date": "2026-12-21T18:43:00+05:30",
            },
            {
                "account_id": bank_acc["id"],
                "transaction_type": "income",
                "amount": "15000.00",
                "description": "Received from SUVHAM NAYAK",
                "transaction_date": "2026-12-21T10:43:00+05:30",
            },
            {
                "account_id": bank_acc["id"],
                "transaction_type": "expense",
                "amount": "10.00",
                "description": "Paid to ROSHNI TIRKEY",
                "transaction_date": "2026-12-19T12:00:00+05:30",
            },
        ]
    })
    assert good_batch.status_code == 201
    assert good_batch.json()["created_count"] == 3

    accs_after_ok = client.get("/api/v1/accounts", headers=headers).json()
    bal = Decimal(str(next(a for a in accs_after_ok if a["id"] == bank_acc["id"])["current_balance"]))
    assert bal == Decimal("15450.00")







