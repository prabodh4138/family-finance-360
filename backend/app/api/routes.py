import csv
import io
import json
import time as time_mod
import uuid
from datetime import datetime, timezone, time, timedelta
from decimal import Decimal
from fastapi import APIRouter, Depends, HTTPException, Query, Response
from sqlalchemy import func, or_
from sqlalchemy.orm import Session
from app.core.config import settings
from app.core.database import get_db
from app.core.email_service import send_otp_email
from app.core.security import (
    hash_password, verify_password, create_access_token,
    generate_otp_code, hash_otp, verify_otp_hash
)
from app.models.entities import (
    User, Household, FamilyMember, Account, Transaction, AuditLog,
    Category, Budget, SavingsGoal, Loan, TransactionType, PasswordResetOTP, AppRelease
)
from app.schemas.api import (
    RegisterIn, LoginIn, TokenOut, UserMeOut, ChangePasswordIn,
    ForgotPasswordIn, ForgotPasswordOut, VerifyResetOtpIn, VerifyResetOtpOut, ResetPasswordWithOtpIn,
    MemberIn, MemberOut, MemberUpdateIn, MemberPasswordResetIn,
    AccountIn, AccountOut, AccountUpdateIn, TransferIn, TransferOut,
    CategoryIn, CategoryOut,
    TransactionIn, TransactionUpdateIn, TransactionOut, BatchTransactionIn, BatchTransactionOut,
    DashboardOut, MemberBalanceOut, CategoryBreakdown, MonthlyTrend,
    BudgetIn, BudgetOut,
    SavingsGoalIn, SavingsGoalOut, SavingsGoalContributeIn,
    LoanIn, LoanOut, LoanRepaymentIn,
    AccountStatementOut, StatementEntryOut,
    HouseholdUpdateIn, AuditLogOut,
    AdminResetDatabaseIn, AdminResetDatabaseOut, AdminRestoreBackupIn,
    FamilySummaryOut, FamilyCreateIn, SwitchFamilyIn,
    AppReleaseIn, AppReleaseOut, AppVersionCheckOut
)
from app.api.deps import current_user, current_household, require_admin

router = APIRouter()

DEFAULT_CATEGORIES = [
    # Expense
    ("Groceries & Food", TransactionType.expense),
    ("Housing & Rent", TransactionType.expense),
    ("Electricity & Utilities", TransactionType.expense),
    ("Transportation & Fuel", TransactionType.expense),
    ("Healthcare & Medical", TransactionType.expense),
    ("Education & Learning", TransactionType.expense),
    ("Shopping & Clothing", TransactionType.expense),
    ("Entertainment & Dining", TransactionType.expense),
    ("Household & Maintenance", TransactionType.expense),
    ("Office (Sekura)", TransactionType.expense),
    ("Loans & Lending", TransactionType.expense),
    ("Miscellaneous", TransactionType.expense),
    # Income
    ("Salary & Wages", TransactionType.income),
    ("Business & Freelancing", TransactionType.income),
    ("Office (Sekura)", TransactionType.income),
    ("Investments & Dividends", TransactionType.income),
    ("Loan Repayments Received", TransactionType.income),
    ("Gifts & Grants", TransactionType.income),
    ("Rental Income", TransactionType.income),
    ("Other Income", TransactionType.income),
]

def ensure_default_categories(household_id: str, db: Session):
    existing = db.query(Category.name, Category.transaction_type).filter(Category.household_id == household_id).all()
    existing_keys = {(name.strip().lower(), tx_type) for (name, tx_type) in existing}
    added = False
    for name, tx_type in DEFAULT_CATEGORIES:
        if (name.strip().lower(), tx_type) not in existing_keys:
            db.add(Category(household_id=household_id, name=name, transaction_type=tx_type))
            existing_keys.add((name.strip().lower(), tx_type))
            added = True
    if added:
        db.commit()


# ==========================================
# BALANCE CALCULATION HELPER
# ==========================================

def compute_account_balance(account: Account, household_id: str, db: Session, up_to_datetime: datetime | None = None) -> Decimal:
    """
    Computes exact real-time available balance for an account:
    Opening Balance + Incomes - Expenses + Transfers In - Transfers Out
    """
    bal = Decimal(str(account.opening_balance))

    q = db.query(Transaction).filter(
        Transaction.household_id == household_id,
        Transaction.account_id == account.id,
        Transaction.deleted_at.is_(None)
    )
    if up_to_datetime:
        q = q.filter(Transaction.transaction_date <= up_to_datetime)

    txs = q.all()
    for tx in txs:
        amt = Decimal(str(tx.amount))
        if tx.transaction_type == TransactionType.income:
            bal += amt
        elif tx.transaction_type == TransactionType.expense:
            bal -= amt
        elif tx.transaction_type == TransactionType.transfer:
            if tx.direction == "in":
                bal += amt
            elif tx.direction == "out":
                bal -= amt
    return bal


# ==========================================
# AUTHENTICATION
# ==========================================

@router.post("/auth/register", response_model=TokenOut, status_code=201)
def register(payload: RegisterIn, db: Session = Depends(get_db)):
    email = payload.email.lower().strip()
    if db.query(User).filter(func.lower(User.email) == email).first():
        raise HTTPException(status_code=409, detail="Email already registered. Please sign in.")

    # Check if a Family Admin invited this email
    invited_member = db.query(FamilyMember).filter(func.lower(FamilyMember.email) == email).first()

    if invited_member:
        # Joining an existing household that invited this email!
        user = User(
            email=email,
            full_name=payload.full_name or invited_member.name,
            password_hash=hash_password(payload.password),
            role=invited_member.role or "member",
            household_id=invited_member.household_id
        )
        db.add(user)
        db.flush()
        invited_member.user_id = user.id
        db.commit()
        return TokenOut(access_token=create_access_token(user.id))

    # If not invited: Registering a brand new household as Admin
    user = User(
        email=email,
        full_name=payload.full_name,
        password_hash=hash_password(payload.password),
        role="admin"
    )
    db.add(user)
    db.flush()

    household_name = payload.household_name or f"{payload.full_name}'s Family"
    household = Household(owner_id=user.id, name=household_name, currency="INR")
    db.add(household)
    db.flush()

    user.household_id = household.id

    # Create self family member
    self_member = FamilyMember(
        household_id=household.id,
        user_id=user.id,
        name=payload.full_name,
        email=email,
        role="admin",
        relationship_label="Self"
    )
    db.add(self_member)
    db.flush()

    # Default Cash and Bank accounts assigned to self_member
    db.add(Account(
        household_id=household.id,
        member_id=self_member.id,
        name="Cash in Hand",
        account_type="cash",
        opening_balance=Decimal("0.00")
    ))
    db.add(Account(
        household_id=household.id,
        member_id=self_member.id,
        name="Primary Bank Account",
        account_type="bank",
        opening_balance=Decimal("0.00")
    ))

    # Seed default categories
    for name, tx_type in DEFAULT_CATEGORIES:
        db.add(Category(household_id=household.id, name=name, transaction_type=tx_type))

    db.commit()
    return TokenOut(access_token=create_access_token(user.id))

@router.post("/auth/login", response_model=TokenOut)
def login(payload: LoginIn, db: Session = Depends(get_db)):
    user = db.query(User).filter(func.lower(User.email) == payload.email.lower().strip()).first()
    if not user or not verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Incorrect email or password")
    if not user.is_active:
        raise HTTPException(status_code=403, detail="User account is deactivated")
    return TokenOut(access_token=create_access_token(user.id), must_change_password=user.must_change_password)

@router.get("/auth/me", response_model=UserMeOut)
def me(user: User = Depends(current_user), h: Household = Depends(current_household), db: Session = Depends(get_db)):
    linked_member = db.query(FamilyMember).filter(FamilyMember.user_id == user.id).first()
    return UserMeOut(
        id=user.id,
        email=user.email,
        full_name=user.full_name,
        role=user.role,
        household_id=h.id,
        household_name=h.name,
        currency=h.currency,
        member_id=linked_member.id if linked_member else None,
        member_name=linked_member.name if linked_member else user.full_name,
        must_change_password=user.must_change_password
    )

@router.post("/auth/change-password")
def change_password(
    payload: ChangePasswordIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    user.password_hash = hash_password(payload.new_password)
    user.must_change_password = False
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="user",
        entity_id=user.id,
        action="change_password",
        details=f"User {user.email} updated their password."
    ))
    db.commit()
    return {"message": "Password changed successfully."}


MAX_OTP_ATTEMPTS = 5


def _as_utc(dt: datetime) -> datetime:
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def _find_otp_target(email_clean: str, db: Session) -> tuple[User | None, FamilyMember | None]:
    user = db.query(User).filter(func.lower(User.email) == email_clean).first()
    if user:
        if not user.is_active:
            raise HTTPException(status_code=403, detail="User account is deactivated. Contact your Family Admin.")
        return user, None
    invited_member = db.query(FamilyMember).filter(
        func.lower(FamilyMember.email) == email_clean,
        FamilyMember.is_active.is_(True)
    ).first()
    if invited_member:
        return None, invited_member
    raise HTTPException(
        status_code=404,
        detail="No registered or invited account found with this email address."
    )


def _verify_active_otp(email_clean: str, otp_code: str, db: Session) -> PasswordResetOTP:
    record = (
        db.query(PasswordResetOTP)
        .filter(
            func.lower(PasswordResetOTP.email) == email_clean,
            PasswordResetOTP.used_at.is_(None),
        )
        .order_by(PasswordResetOTP.created_at.desc())
        .first()
    )
    if not record:
        raise HTTPException(status_code=400, detail="No active OTP found for this email. Please request a new OTP.")

    now = datetime.now(timezone.utc)
    if _as_utc(record.expires_at) < now:
        record.used_at = now
        db.commit()
        raise HTTPException(status_code=400, detail="OTP has expired. Please request a new OTP.")

    if record.attempts >= MAX_OTP_ATTEMPTS:
        record.used_at = now
        db.commit()
        raise HTTPException(status_code=429, detail="Too many incorrect OTP attempts. Please request a new OTP.")

    if not verify_otp_hash(email_clean, otp_code, record.otp_hash):
        record.attempts += 1
        if record.attempts >= MAX_OTP_ATTEMPTS:
            record.used_at = now
        db.commit()
        remaining = max(0, MAX_OTP_ATTEMPTS - record.attempts)
        if remaining == 0:
            raise HTTPException(status_code=429, detail="Too many incorrect OTP attempts. Please request a new OTP.")
        raise HTTPException(status_code=400, detail=f"Invalid OTP code. {remaining} attempt(s) remaining.")

    return record


@router.post("/auth/forgot-password", response_model=ForgotPasswordOut)
def forgot_password(payload: ForgotPasswordIn, db: Session = Depends(get_db)):
    email_clean = payload.email.lower().strip()
    user, invited_member = _find_otp_target(email_clean, db)
    display_name = user.full_name if user else invited_member.name

    now = datetime.now(timezone.utc)
    # Invalidate any earlier unused OTPs for this email
    db.query(PasswordResetOTP).filter(
        func.lower(PasswordResetOTP.email) == email_clean,
        PasswordResetOTP.used_at.is_(None),
    ).update({"used_at": now}, synchronize_session=False)

    otp_code = generate_otp_code()
    otp_record = PasswordResetOTP(
        user_id=user.id if user else None,
        email=email_clean,
        otp_hash=hash_otp(email_clean, otp_code),
        expires_at=now + timedelta(minutes=settings.otp_expire_minutes),
    )
    db.add(otp_record)

    sent, mode, err = send_otp_email(email_clean, display_name, otp_code)
    if sent:
        db.commit()
        return ForgotPasswordOut(
            message=f"A 6-digit verification OTP has been sent to {email_clean}. Please check your inbox and spam folder.",
            email=email_clean,
            expires_in_minutes=settings.otp_expire_minutes,
            delivery_mode=mode,
            dev_otp=None,
        )

    if mode == "unconfigured" and settings.environment != "production":
        db.commit()
        print(f"[DEV OTP] Password reset OTP for {email_clean}: {otp_code}")
        return ForgotPasswordOut(
            message=f"Local Dev Mode (SMTP not configured): Use verification OTP {otp_code} for {email_clean}.",
            email=email_clean,
            expires_in_minutes=settings.otp_expire_minutes,
            delivery_mode="dev_fallback",
            dev_otp=otp_code,
        )

    db.rollback()
    if mode == "unconfigured":
        raise HTTPException(
            status_code=503,
            detail="Email OTP delivery (SMTP / Resend) is not configured on the server. Set SMTP_HOST, SMTP_USER, and SMTP_PASSWORD (or RESEND_API_KEY) in environment variables.",
        )
    raise HTTPException(
        status_code=502,
        detail=f"Failed to send OTP email ({err}). Please check email server configuration.",
    )


@router.post("/auth/verify-reset-otp", response_model=VerifyResetOtpOut)
def verify_reset_otp(payload: VerifyResetOtpIn, db: Session = Depends(get_db)):
    email_clean = payload.email.lower().strip()
    _verify_active_otp(email_clean, payload.otp, db)
    return VerifyResetOtpOut(valid=True, message="OTP verified successfully. You can now set a new password.")


@router.post("/auth/reset-password-otp", response_model=TokenOut)
def reset_password_with_otp(payload: ResetPasswordWithOtpIn, db: Session = Depends(get_db)):
    email_clean = payload.email.lower().strip()
    otp_record = _verify_active_otp(email_clean, payload.otp, db)
    user, invited_member = _find_otp_target(email_clean, db)

    if user:
        user.password_hash = hash_password(payload.new_password)
        user.must_change_password = False
    else:
        # Provision user for an admin-invited family member who never set an initial password
        user = User(
            email=email_clean,
            full_name=invited_member.name,
            password_hash=hash_password(payload.new_password),
            role=invited_member.role or "member",
            household_id=invited_member.household_id,
            must_change_password=False,
        )
        db.add(user)
        db.flush()
        invited_member.user_id = user.id

    otp_record.used_at = datetime.now(timezone.utc)

    if user.household_id:
        db.add(AuditLog(
            household_id=user.household_id,
            actor_user_id=user.id,
            entity_type="user",
            entity_id=user.id,
            action="password_reset_otp",
            details=f"User {user.email} reset password using Email OTP."
        ))

    db.commit()
    return TokenOut(access_token=create_access_token(user.id), must_change_password=False)


# ==========================================
# CATEGORIES
# ==========================================

@router.get("/categories", response_model=list[CategoryOut])
def list_categories(h: Household = Depends(current_household), db: Session = Depends(get_db)):
    ensure_default_categories(h.id, db)
    return db.query(Category).filter(
        Category.household_id == h.id,
        Category.is_active.is_(True)
    ).order_by(Category.transaction_type, Category.name).all()

@router.post("/categories", response_model=CategoryOut, status_code=201)
def add_category(payload: CategoryIn, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    clean_name = payload.name.strip()
    existing = db.query(Category).filter(
        Category.household_id == h.id,
        func.lower(Category.name) == clean_name.lower(),
        Category.transaction_type == payload.transaction_type,
    ).first()
    if existing:
        if not existing.is_active:
            existing.is_active = True
            db.commit()
            db.refresh(existing)
        return existing
    cat = Category(household_id=h.id, name=clean_name, transaction_type=payload.transaction_type)
    db.add(cat)
    db.commit()
    db.refresh(cat)
    return cat


# ==========================================
# FAMILY MEMBERS
# ==========================================

@router.get("/members", response_model=list[MemberOut])
def list_members(h: Household = Depends(current_household), db: Session = Depends(get_db)):
    members = db.query(FamilyMember).filter(FamilyMember.household_id == h.id).order_by(FamilyMember.name).all()
    results = []
    for m in members:
        accs = db.query(Account).filter(Account.household_id == h.id, Account.member_id == m.id, Account.is_active.is_(True)).all()
        tot_bal = sum((compute_account_balance(a, h.id, db) for a in accs), Decimal("0.00"))
        results.append(MemberOut(
            id=m.id,
            name=m.name,
            relationship_label=m.relationship_label,
            email=m.email,
            role=m.role,
            user_id=m.user_id,
            household_id=h.id,
            household_name=h.name,
            can_login=bool(m.user_id or m.email),
            is_active=m.is_active,
            account_count=len(accs),
            total_balance=tot_bal
        ))
    return results


def _get_accessible_admin_households(user: User, db: Session) -> list[Household]:
    owned = db.query(Household).filter(Household.owner_id == user.id).all()
    admin_member_h_ids = [
        row[0]
        for row in db.query(FamilyMember.household_id)
        .filter(
            FamilyMember.user_id == user.id,
            FamilyMember.role == "admin",
            FamilyMember.is_active.is_(True),
        )
        .all()
    ]
    by_id: dict[str, Household] = {hh.id: hh for hh in owned}
    if admin_member_h_ids:
        for hh in db.query(Household).filter(Household.id.in_(admin_member_h_ids)).all():
            by_id[hh.id] = hh
    if user.household_id and user.household_id not in by_id:
        active = db.get(Household, user.household_id)
        if active:
            by_id[active.id] = active
    return sorted(by_id.values(), key=lambda x: x.created_at)


def _resolve_target_household(
    target_household_id: str | None,
    user: User,
    active_h: Household,
    db: Session,
) -> Household:
    if not target_household_id or target_household_id == active_h.id:
        return active_h
    accessible = {hh.id: hh for hh in _get_accessible_admin_households(user, db)}
    target_h = accessible.get(target_household_id)
    if target_h:
        return target_h
    exists = db.get(Household, target_household_id)
    if not exists:
        raise HTTPException(status_code=404, detail="Selected target family/household not found.")
    raise HTTPException(status_code=403, detail="You do not have admin access to the selected target family.")


@router.post("/members", response_model=MemberOut, status_code=201)
def add_member(
    payload: MemberIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    if user.role != "admin":
        raise HTTPException(status_code=403, detail="Only family administrators can add new family members.")

    target_h = _resolve_target_household(payload.household_id, user, h, db)
    email_clean = payload.email.lower().strip() if payload.email else None
    new_user_id = None

    if email_clean:
        # Check if already in target family
        existing_fm = db.query(FamilyMember).filter(
            FamilyMember.household_id == target_h.id,
            func.lower(FamilyMember.email) == email_clean
        ).first()
        if existing_fm:
            raise HTTPException(status_code=409, detail=f"A family member with email '{email_clean}' is already in '{target_h.name}'.")

        # Check if User already exists
        existing_u = db.query(User).filter(func.lower(User.email) == email_clean).first()
        if existing_u:
            if existing_u.household_id and existing_u.household_id != target_h.id:
                raise HTTPException(status_code=409, detail=f"Email '{email_clean}' is already registered with another family.")
            new_user_id = existing_u.id
        elif payload.initial_password:
            # Create User record immediately with initial password so they can log in!
            new_u = User(
                email=email_clean,
                full_name=payload.name,
                password_hash=hash_password(payload.initial_password),
                role=payload.role,
                household_id=target_h.id,
                must_change_password=True
            )
            db.add(new_u)
            db.flush()
            new_user_id = new_u.id

    member = FamilyMember(
        household_id=target_h.id,
        user_id=new_user_id,
        name=payload.name,
        email=email_clean,
        role=payload.role,
        relationship_label=payload.relationship_label,
        is_active=True
    )
    db.add(member)
    db.flush()

    # Optionally create an initial account for this member
    if payload.initial_account_name:
        initial_acc = Account(
            household_id=target_h.id,
            member_id=member.id,
            name=payload.initial_account_name,
            account_type=payload.initial_account_type or "bank",
            opening_balance=payload.initial_account_balance or Decimal("0.00")
        )
        db.add(initial_acc)

    # Audit log
    db.add(AuditLog(
        household_id=target_h.id,
        actor_user_id=user.id,
        entity_type="member",
        entity_id=member.id,
        action="create",
        details=f"Admin added family member {member.name} to '{target_h.name}' ({member.relationship_label}, Role: {member.role}, Email: {member.email})"
    ))

    db.commit()
    db.refresh(member)

    accs = db.query(Account).filter(Account.household_id == target_h.id, Account.member_id == member.id, Account.is_active.is_(True)).all()
    tot_bal = sum((compute_account_balance(a, target_h.id, db) for a in accs), Decimal("0.00"))

    return MemberOut(
        id=member.id,
        name=member.name,
        relationship_label=member.relationship_label,
        email=member.email,
        role=member.role,
        user_id=member.user_id,
        household_id=target_h.id,
        household_name=target_h.name,
        can_login=bool(member.user_id or member.email),
        is_active=member.is_active,
        account_count=len(accs),
        total_balance=tot_bal
    )

@router.put("/members/{member_id}", response_model=MemberOut)
@router.patch("/members/{member_id}", response_model=MemberOut)
def update_member(
    member_id: str,
    payload: MemberUpdateIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    if user.role != "admin":
        raise HTTPException(status_code=403, detail="Only family administrators can update members.")

    member = db.query(FamilyMember).filter(FamilyMember.id == member_id, FamilyMember.household_id == h.id).first()
    if not member:
        raise HTTPException(status_code=404, detail="Family member not found")

    if payload.name is not None:
        member.name = payload.name
    if payload.relationship_label is not None:
        member.relationship_label = payload.relationship_label
    if payload.role is not None:
        member.role = payload.role
        if member.user_id:
            u = db.get(User, member.user_id)
            if u:
                u.role = payload.role
    if payload.email is not None:
        email_clean = payload.email.lower().strip()
        member.email = email_clean
        if member.user_id:
            u = db.get(User, member.user_id)
            if u:
                u.email = email_clean
    if payload.is_active is not None:
        member.is_active = payload.is_active
        if member.user_id:
            u = db.get(User, member.user_id)
            if u:
                u.is_active = payload.is_active

    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="member",
        entity_id=member.id,
        action="update",
        details=f"Admin updated member {member.name}"
    ))
    db.commit()
    db.refresh(member)

    accs = db.query(Account).filter(Account.household_id == h.id, Account.member_id == member.id, Account.is_active.is_(True)).all()
    tot_bal = sum((compute_account_balance(a, h.id, db) for a in accs), Decimal("0.00"))

    return MemberOut(
        id=member.id,
        name=member.name,
        relationship_label=member.relationship_label,
        email=member.email,
        role=member.role,
        user_id=member.user_id,
        can_login=bool(member.user_id or member.email),
        is_active=member.is_active,
        account_count=len(accs),
        total_balance=tot_bal
    )

@router.post("/members/{member_id}/reset-password")
def reset_member_password(
    member_id: str,
    payload: MemberPasswordResetIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    member = db.query(FamilyMember).filter(FamilyMember.id == member_id, FamilyMember.household_id == h.id).first()
    if not member:
        raise HTTPException(status_code=404, detail="Family member not found")

    if not member.user_id:
        if not member.email:
            raise HTTPException(status_code=422, detail="Member does not have an email address. Please update member with an email first.")
        new_u = User(
            email=member.email.lower(),
            full_name=member.name,
            password_hash=hash_password(payload.new_password),
            role=member.role,
            household_id=h.id,
            must_change_password=True
        )
        db.add(new_u)
        db.flush()
        member.user_id = new_u.id
    else:
        target_user = db.get(User, member.user_id)
        if not target_user:
            raise HTTPException(status_code=404, detail="User account not found")
        target_user.password_hash = hash_password(payload.new_password)
        target_user.must_change_password = True

    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="member",
        entity_id=member.id,
        action="reset_password",
        details=f"Admin reset password for member {member.name}"
    ))
    db.commit()
    return {"message": f"Password successfully updated for {member.name}. They can now log in using {member.email}."}

@router.delete("/members/{member_id}", status_code=204)
def deactivate_member(member_id: str, user: User = Depends(require_admin), h: Household = Depends(current_household), db: Session = Depends(get_db)):
    member = db.query(FamilyMember).filter(FamilyMember.id == member_id, FamilyMember.household_id == h.id).first()
    if not member:
        raise HTTPException(status_code=404, detail="Family member not found")
    member.is_active = False
    if member.user_id:
        u = db.get(User, member.user_id)
        if u:
            u.is_active = False
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="member",
        entity_id=member.id,
        action="deactivate",
        details=f"Admin deactivated member {member.name}"
    ))
    db.commit()


# ==========================================
# ACCOUNTS & FUND TRANSFERS
# ==========================================

@router.get("/accounts", response_model=list[AccountOut])
def list_accounts(h: Household = Depends(current_household), db: Session = Depends(get_db)):
    accounts = db.query(Account).filter(Account.household_id == h.id, Account.is_active.is_(True)).all()
    results = []
    for acc in accounts:
        balance = compute_account_balance(acc, h.id, db)
        member_name = acc.member.name if acc.member else "Joint / Family"
        results.append(AccountOut(
            id=acc.id,
            name=acc.name,
            account_type=acc.account_type,
            opening_balance=acc.opening_balance,
            current_balance=balance,
            member_id=acc.member_id,
            member_name=member_name,
            is_active=acc.is_active
        ))
    return results

@router.post("/accounts", response_model=AccountOut, status_code=201)
def add_account(payload: AccountIn, user: User = Depends(current_user), h: Household = Depends(current_household), db: Session = Depends(get_db)):
    member_id = payload.member_id
    if member_id:
        member = db.query(FamilyMember).filter(FamilyMember.id == member_id, FamilyMember.household_id == h.id).first()
        if not member:
            raise HTTPException(status_code=404, detail="Selected family member not found")

    account = Account(
        household_id=h.id,
        name=payload.name,
        account_type=payload.account_type,
        opening_balance=payload.opening_balance,
        member_id=member_id
    )
    db.add(account)
    db.commit()
    db.refresh(account)

    member_name = account.member.name if account.member else "Joint / Family"
    return AccountOut(
        id=account.id,
        name=account.name,
        account_type=account.account_type,
        opening_balance=account.opening_balance,
        current_balance=account.opening_balance,
        member_id=account.member_id,
        member_name=member_name,
        is_active=account.is_active
    )

@router.put("/accounts/{account_id}", response_model=AccountOut)
@router.patch("/accounts/{account_id}", response_model=AccountOut)
def update_account(
    account_id: str,
    payload: AccountUpdateIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    if user.role != "admin":
        raise HTTPException(status_code=403, detail="Only family administrators can edit account details.")

    account = db.query(Account).filter(Account.id == account_id, Account.household_id == h.id).first()
    if not account:
        raise HTTPException(status_code=404, detail="Account not found")

    if payload.name is not None:
        account.name = payload.name
    if payload.account_type is not None:
        account.account_type = payload.account_type
    if payload.opening_balance is not None:
        account.opening_balance = payload.opening_balance
    if payload.member_id is not None:
        if payload.member_id == "":
            account.member_id = None
        else:
            m = db.query(FamilyMember).filter(FamilyMember.id == payload.member_id, FamilyMember.household_id == h.id).first()
            if not m:
                raise HTTPException(status_code=404, detail="Family member not found")
            account.member_id = payload.member_id
    if payload.is_active is not None:
        account.is_active = payload.is_active

    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="account",
        entity_id=account.id,
        action="update",
        details=f"Admin updated account {account.name}"
    ))
    db.commit()
    db.refresh(account)

    bal = compute_account_balance(account, h.id, db)
    member_name = account.member.name if account.member else "Joint / Family"
    return AccountOut(
        id=account.id,
        name=account.name,
        account_type=account.account_type,
        opening_balance=account.opening_balance,
        current_balance=bal,
        member_id=account.member_id,
        member_name=member_name,
        is_active=account.is_active
    )

@router.delete("/accounts/{account_id}", status_code=204)
def deactivate_account(
    account_id: str,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    account = db.query(Account).filter(Account.id == account_id, Account.household_id == h.id).first()
    if not account:
        raise HTTPException(status_code=404, detail="Account not found")
    account.is_active = False
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="account",
        entity_id=account.id,
        action="deactivate",
        details=f"Admin deactivated account {account.name}"
    ))
    db.commit()

@router.post("/accounts/transfer", response_model=TransferOut, status_code=201)
def transfer_funds(
    payload: TransferIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    if payload.from_account_id == payload.to_account_id:
        raise HTTPException(status_code=422, detail="Source and destination accounts must be different.")

    from_acc = db.query(Account).filter(Account.id == payload.from_account_id, Account.household_id == h.id, Account.is_active.is_(True)).first()
    if not from_acc:
        raise HTTPException(status_code=404, detail="Source account not found.")

    to_acc = db.query(Account).filter(Account.id == payload.to_account_id, Account.household_id == h.id, Account.is_active.is_(True)).first()
    if not to_acc:
        raise HTTPException(status_code=404, detail="Destination account not found.")

    # 1. REQUIREMENT: Account balance cannot be negative
    from_balance = compute_account_balance(from_acc, h.id, db)
    if from_balance < payload.amount:
        raise HTTPException(
            status_code=422,
            detail=f"Insufficient balance in '{from_acc.name}'. Available: ₹{from_balance:,.2f}, required: ₹{payload.amount:,.2f}. Transaction cannot be done."
        )

    # 2. Record Debit (Transfer Out)
    out_member_id = from_acc.member_id or payload.member_id
    in_member_id = to_acc.member_id or payload.member_id

    tx_out = Transaction(
        household_id=h.id,
        account_id=from_acc.id,
        transfer_account_id=to_acc.id,
        member_id=out_member_id,
        transaction_type=TransactionType.transfer,
        direction="out",
        amount=payload.amount,
        description=f"Transfer to {to_acc.name}: {payload.description}",
        transaction_date=payload.transaction_date
    )
    db.add(tx_out)

    # 3. Record Credit (Transfer In)
    tx_in = Transaction(
        household_id=h.id,
        account_id=to_acc.id,
        transfer_account_id=from_acc.id,
        member_id=in_member_id,
        transaction_type=TransactionType.transfer,
        direction="in",
        amount=payload.amount,
        description=f"Transfer from {from_acc.name}: {payload.description}",
        transaction_date=payload.transaction_date
    )
    db.add(tx_in)

    db.add(AuditLog(household_id=h.id, actor_user_id=user.id, entity_type="transfer", entity_id=from_acc.id, action="transfer_funds"))
    db.commit()

    new_from_balance = compute_account_balance(from_acc, h.id, db)
    new_to_balance = compute_account_balance(to_acc, h.id, db)

    return TransferOut(
        message=f"Transferred ₹{payload.amount:,.2f} from {from_acc.name} to {to_acc.name}.",
        amount=payload.amount,
        from_account_id=from_acc.id,
        from_account_name=from_acc.name,
        from_account_balance=new_from_balance,
        to_account_id=to_acc.id,
        to_account_name=to_acc.name,
        to_account_balance=new_to_balance
    )


# ==========================================
# TRANSACTIONS
# ==========================================

def format_tx_out(tx: Transaction) -> TransactionOut:
    return TransactionOut(
        id=tx.id,
        account_id=tx.account_id,
        account_name=tx.account.name if tx.account else None,
        member_id=tx.member_id,
        member_name=tx.member.name if tx.member else None,
        category_id=tx.category_id,
        category_name=tx.category.name if tx.category else None,
        transfer_account_id=tx.transfer_account_id,
        transfer_account_name=tx.transfer_account.name if tx.transfer_account else None,
        direction=tx.direction,
        loan_id=tx.loan_id,
        transaction_type=tx.transaction_type,
        amount=tx.amount,
        description=tx.description,
        transaction_date=tx.transaction_date,
        client_request_id=tx.client_request_id
    )

@router.get("/transactions", response_model=list[TransactionOut])
def list_transactions(
    type: str | None = None,
    member_id: str | None = None,
    account_id: str | None = None,
    category_id: str | None = None,
    month: str | None = None,
    search: str | None = None,
    limit: int = Query(100, ge=1, le=500),
    offset: int = Query(0, ge=0),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    q = db.query(Transaction).filter(
        Transaction.household_id == h.id,
        Transaction.deleted_at.is_(None)
    )
    if type and type in [t.value for t in TransactionType]:
        q = q.filter(Transaction.transaction_type == type)
    if member_id:
        q = q.filter(Transaction.member_id == member_id)
    if account_id:
        q = q.filter(Transaction.account_id == account_id)
    if category_id:
        q = q.filter(Transaction.category_id == category_id)
    if month:
        try:
            dt = datetime.strptime(month, "%Y-%m")
            q = q.filter(
                func.extract("year", Transaction.transaction_date) == dt.year,
                func.extract("month", Transaction.transaction_date) == dt.month
            )
        except ValueError:
            pass
    if search:
        s = f"%{search.strip().lower()}%"
        q = q.filter(func.lower(Transaction.description).like(s))

    items = q.order_by(Transaction.transaction_date.desc()).offset(offset).limit(limit).all()
    return [format_tx_out(tx) for tx in items]

def _prepare_single_transaction(
    payload: TransactionIn,
    user: User,
    h: Household,
    db: Session,
    running_balances: dict[str, tuple[Account, Decimal]] | None = None,
) -> tuple[Transaction, bool]:
    """Validate and prepare a Transaction for insertion; returns (tx, already_existed)."""
    if payload.transaction_type not in (TransactionType.income, TransactionType.expense):
        raise HTTPException(status_code=422, detail="Only 'income' or 'expense' transactions can be recorded here.")

    account = db.query(Account).filter(
        Account.id == payload.account_id,
        Account.household_id == h.id,
        Account.is_active.is_(True),
    ).first()
    if not account:
        raise HTTPException(status_code=422, detail="Select a valid household account")
    if payload.member_id:
        member = db.query(FamilyMember).filter(
            FamilyMember.id == payload.member_id,
            FamilyMember.household_id == h.id,
            FamilyMember.is_active.is_(True),
        ).first()
        if not member:
            raise HTTPException(status_code=422, detail="Select an active family member")
    if payload.category_id:
        category = db.query(Category).filter(
            Category.id == payload.category_id,
            Category.household_id == h.id,
        ).first()
        if not category:
            raise HTTPException(status_code=422, detail="Select a valid category")
    if payload.client_request_id:
        existing = db.query(Transaction).filter(
            Transaction.household_id == h.id,
            Transaction.client_request_id == payload.client_request_id,
        ).first()
        if existing:
            return existing, True

    if running_balances is not None:
        if account.id not in running_balances:
            running_balances[account.id] = (account, compute_account_balance(account, h.id, db))
        current_bal = running_balances[account.id][1]
    else:
        current_bal = compute_account_balance(account, h.id, db)

    if payload.transaction_type == TransactionType.expense:
        if current_bal < payload.amount:
            raise HTTPException(
                status_code=422,
                detail=f"Account balance cannot be negative. Account '{account.name}' has balance ₹{current_bal:,.2f}, cannot debit ₹{payload.amount:,.2f}."
            )
        next_bal = current_bal - Decimal(str(payload.amount))
    else:
        next_bal = current_bal + Decimal(str(payload.amount))

    if running_balances is not None:
        running_balances[account.id] = (account, next_bal)

    direction = "out" if payload.transaction_type == TransactionType.expense else "in"
    tx = Transaction(
        household_id=h.id,
        direction=direction,
        **payload.model_dump()
    )
    db.add(tx)
    db.flush()
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="transaction",
        entity_id=tx.id,
        action="create",
        details=f"{payload.transaction_type.value}: ₹{payload.amount} ({payload.description[:60]})",
    ))
    return tx, False


@router.post("/transactions", response_model=TransactionOut, status_code=201)
def add_transaction(
    payload: TransactionIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    tx, existed = _prepare_single_transaction(payload, user, h, db)
    if existed:
        return format_tx_out(tx)
    db.commit()
    db.refresh(tx)
    return format_tx_out(tx)


@router.post("/transactions/batch", response_model=BatchTransactionOut, status_code=201)
def add_transactions_batch(
    payload: BatchTransactionIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    """Import multiple reviewed transactions atomically in chronological order."""
    running_balances: dict[str, tuple[Account, Decimal]] = {}
    ordered_items = sorted(payload.items, key=lambda x: x.transaction_date)
    created_txs: list[Transaction] = []
    try:
        for item in ordered_items:
            tx, _ = _prepare_single_transaction(item, user, h, db, running_balances=running_balances)
            created_txs.append(tx)
        db.commit()
    except HTTPException:
        db.rollback()
        raise
    except Exception as exc:
        db.rollback()
        raise HTTPException(status_code=500, detail=f"Batch transaction import failed: {exc}")

    for tx in created_txs:
        db.refresh(tx)
    return BatchTransactionOut(
        created_count=len(created_txs),
        transactions=[format_tx_out(tx) for tx in created_txs],
    )

@router.patch("/transactions/{transaction_id}", response_model=TransactionOut)
def update_transaction(
    transaction_id: str,
    payload: TransactionUpdateIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    tx = db.query(Transaction).filter(Transaction.id == transaction_id, Transaction.household_id == h.id, Transaction.deleted_at.is_(None)).first()
    if not tx:
        raise HTTPException(status_code=404, detail="Transaction not found")

    target_acc_id = payload.account_id or tx.account_id
    target_acc = db.query(Account).filter(Account.id == target_acc_id, Account.household_id == h.id).first()
    if not target_acc:
        raise HTTPException(status_code=422, detail="Invalid account")

    target_type = payload.transaction_type or tx.transaction_type
    target_amount = payload.amount if payload.amount is not None else tx.amount

    # Balance check if expense
    if target_type == TransactionType.expense:
        # compute balance excluding current tx
        current_bal = compute_account_balance(target_acc, h.id, db)
        if tx.account_id == target_acc_id and tx.transaction_type == TransactionType.expense:
            available_bal = current_bal + Decimal(str(tx.amount))
        else:
            available_bal = current_bal

        if available_bal < target_amount:
            raise HTTPException(
                status_code=422,
                detail=f"Account balance cannot be negative. Account '{target_acc.name}' has available balance ₹{available_bal:,.2f}, cannot debit ₹{target_amount:,.2f}."
            )

    data = payload.model_dump(exclude_unset=True)
    for k, v in data.items():
        setattr(tx, k, v)

    if tx.transaction_type == TransactionType.expense:
        tx.direction = "out"
    elif tx.transaction_type == TransactionType.income:
        tx.direction = "in"

    db.add(AuditLog(household_id=h.id, actor_user_id=user.id, entity_type="transaction", entity_id=tx.id, action="update"))
    db.commit()
    db.refresh(tx)
    return format_tx_out(tx)

@router.delete("/transactions/{transaction_id}", status_code=204)
def delete_transaction(
    transaction_id: str,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    tx = db.query(Transaction).filter(Transaction.id == transaction_id, Transaction.household_id == h.id, Transaction.deleted_at.is_(None)).first()
    if not tx:
        raise HTTPException(status_code=404, detail="Transaction not found")
    tx.deleted_at = datetime.now(timezone.utc)
    db.add(AuditLog(household_id=h.id, actor_user_id=user.id, entity_type="transaction", entity_id=tx.id, action="soft_delete"))
    db.commit()


# ==========================================
# LEDGER / BANK STATEMENT (WITH RUNNING BALANCES)
# ==========================================

@router.get("/accounts/{account_id}/statement", response_model=AccountStatementOut)
def get_account_statement(
    account_id: str,
    from_date: str = Query(..., description="From date YYYY-MM-DD"),
    to_date: str = Query(..., description="To date YYYY-MM-DD"),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    account = db.query(Account).filter(Account.id == account_id, Account.household_id == h.id).first()
    if not account:
        raise HTTPException(status_code=404, detail="Account not found")

    try:
        from_dt = datetime.strptime(from_date, "%Y-%m-%d").replace(tzinfo=timezone.utc)
        to_dt = datetime.strptime(to_date, "%Y-%m-%d").replace(hour=23, minute=59, second=59, tzinfo=timezone.utc)
    except ValueError:
        raise HTTPException(status_code=422, detail="Invalid date format. Use YYYY-MM-DD.")

    if from_dt > to_dt:
        raise HTTPException(status_code=422, detail="'from_date' cannot be after 'to_date'.")

    # 1. Opening balance as of from_dt:
    opening_bal = Decimal(str(account.opening_balance))
    prior_txs = db.query(Transaction).filter(
        Transaction.household_id == h.id,
        Transaction.account_id == account.id,
        Transaction.deleted_at.is_(None),
        Transaction.transaction_date < from_dt
    ).all()

    for tx in prior_txs:
        amt = Decimal(str(tx.amount))
        if tx.transaction_type == TransactionType.income:
            opening_bal += amt
        elif tx.transaction_type == TransactionType.expense:
            opening_bal -= amt
        elif tx.transaction_type == TransactionType.transfer:
            if tx.direction == "in":
                opening_bal += amt
            elif tx.direction == "out":
                opening_bal -= amt

    # 2. Transactions during period in chronological order
    period_txs = db.query(Transaction).filter(
        Transaction.household_id == h.id,
        Transaction.account_id == account.id,
        Transaction.deleted_at.is_(None),
        Transaction.transaction_date >= from_dt,
        Transaction.transaction_date <= to_dt
    ).order_by(Transaction.transaction_date.asc(), Transaction.created_at.asc()).all()

    running = opening_bal
    entries: list[StatementEntryOut] = []
    total_debits = Decimal("0.00")
    total_credits = Decimal("0.00")

    for tx in period_txs:
        amt = Decimal(str(tx.amount))
        is_credit = False

        if tx.transaction_type == TransactionType.income:
            is_credit = True
        elif tx.transaction_type == TransactionType.expense:
            is_credit = False
        elif tx.transaction_type == TransactionType.transfer:
            is_credit = (tx.direction == "in")

        if is_credit:
            credit_amt = amt
            debit_amt = Decimal("0.00")
            running += amt
            total_credits += amt
            e_type = "credit"
        else:
            debit_amt = amt
            credit_amt = Decimal("0.00")
            running -= amt
            total_debits += amt
            e_type = "debit"

        entries.append(StatementEntryOut(
            id=tx.id,
            transaction_date=tx.transaction_date,
            description=tx.description,
            entry_type=e_type,
            amount=amt,
            debit_amount=debit_amt,
            credit_amount=credit_amt,
            running_balance=running,
            category_name=tx.category.name if tx.category else None,
            member_name=tx.member.name if tx.member else None,
            transfer_account_name=tx.transfer_account.name if tx.transfer_account else None
        ))

    return AccountStatementOut(
        account_id=account.id,
        account_name=account.name,
        account_type=account.account_type,
        from_date=from_date,
        to_date=to_date,
        opening_balance=opening_bal,
        total_credits=total_credits,
        total_debits=total_debits,
        closing_balance=running,
        transaction_count=len(entries),
        entries=entries
    )

@router.get("/accounts/{account_id}/statement/export/csv")
def export_statement_csv(
    account_id: str,
    from_date: str = Query(..., description="From date YYYY-MM-DD"),
    to_date: str = Query(..., description="To date YYYY-MM-DD"),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    stmt = get_account_statement(account_id=account_id, from_date=from_date, to_date=to_date, h=h, db=db)

    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow([f"ACCOUNT STATEMENT: {stmt.account_name} ({stmt.account_type.upper()})"])
    writer.writerow([f"Period: {stmt.from_date} to {stmt.to_date}"])
    writer.writerow([f"Opening Balance: INR {stmt.opening_balance:,.2f}"])
    writer.writerow([f"Total Credits: INR {stmt.total_credits:,.2f} | Total Debits: INR {stmt.total_debits:,.2f}"])
    writer.writerow([f"Closing Balance: INR {stmt.closing_balance:,.2f}"])
    writer.writerow([])
    writer.writerow(["Date", "Description", "Category", "Member", "Debit (INR)", "Credit (INR)", "Available Balance (INR)"])

    for e in stmt.entries:
        writer.writerow([
            e.transaction_date.strftime("%Y-%m-%d %H:%M"),
            e.description,
            e.category_name or "-",
            e.member_name or "Household",
            str(e.debit_amount) if e.debit_amount > 0 else "",
            str(e.credit_amount) if e.credit_amount > 0 else "",
            str(e.running_balance)
        ])

    filename = f"statement_{stmt.account_name.replace(' ', '_')}_{from_date}_to_{to_date}.csv"
    return Response(
        content=output.getvalue(),
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'}
    )

@router.get("/transactions/export/csv")
def export_transactions_csv(
    month: str | None = None,
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    q = db.query(Transaction).filter(
        Transaction.household_id == h.id,
        Transaction.deleted_at.is_(None)
    )
    if month:
        try:
            dt = datetime.strptime(month, "%Y-%m")
            q = q.filter(
                func.extract("year", Transaction.transaction_date) == dt.year,
                func.extract("month", Transaction.transaction_date) == dt.month
            )
        except ValueError:
            pass

    items = q.order_by(Transaction.transaction_date.desc()).all()

    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(["ID", "Date", "Description", "Type", "Amount (INR)", "Account", "Category", "Family Member"])
    for tx in items:
        writer.writerow([
            tx.id,
            tx.transaction_date.strftime("%Y-%m-%d %H:%M"),
            tx.description,
            tx.transaction_type.value.capitalize(),
            str(tx.amount),
            tx.account.name if tx.account else "",
            tx.category.name if tx.category else "Uncategorized",
            tx.member.name if tx.member else "Household"
        ])

    filename = f"transactions_{month or 'all'}.csv"
    return Response(
        content=output.getvalue(),
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'}
    )


# ==========================================
# DASHBOARD & ANALYTICS
# ==========================================

@router.get("/dashboard/summary", response_model=DashboardOut)
def dashboard_summary(
    month: str | None = None,
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    base_filter = [Transaction.household_id == h.id, Transaction.deleted_at.is_(None)]

    if month:
        try:
            target_dt = datetime.strptime(month, "%Y-%m")
            month_filter = (
                func.extract("year", Transaction.transaction_date) == target_dt.year,
                func.extract("month", Transaction.transaction_date) == target_dt.month
            )
        except ValueError:
            month_filter = (func.date_trunc("month", Transaction.transaction_date) == func.date_trunc("month", func.now()),)
    else:
        month_filter = (func.date_trunc("month", Transaction.transaction_date) == func.date_trunc("month", func.now()),)

    # Incomes & Expenses (Transfers excluded from totals!)
    rows = db.query(
        Transaction.transaction_type,
        func.coalesce(func.sum(Transaction.amount), 0),
        func.count(Transaction.id)
    ).filter(*base_filter, *month_filter).group_by(Transaction.transaction_type).all()

    income = sum((Decimal(str(total)) for typ, total, _ in rows if typ == TransactionType.income), Decimal("0"))
    expenses = sum((Decimal(str(total)) for typ, total, _ in rows if typ == TransactionType.expense), Decimal("0"))
    count = sum(n for typ, _, n in rows if typ in (TransactionType.income, TransactionType.expense))

    # Category Breakdown for Expenses
    cat_rows = db.query(
        Category.name,
        func.coalesce(func.sum(Transaction.amount), 0)
    ).join(Category, Transaction.category_id == Category.id).filter(
        *base_filter,
        *month_filter,
        Transaction.transaction_type == TransactionType.expense
    ).group_by(Category.name).order_by(func.sum(Transaction.amount).desc()).all()

    breakdown = []
    for cat_name, cat_total in cat_rows:
        val = Decimal(str(cat_total))
        pct = float((val / expenses * 100)) if expenses > 0 else 0.0
        breakdown.append(CategoryBreakdown(
            category_name=cat_name,
            total_amount=val,
            transaction_type="expense",
            percentage=round(pct, 1)
        ))

    # Monthly Trend (Last 6 Months)
    trend_rows = db.query(
        func.to_char(Transaction.transaction_date, 'YYYY-MM').label("m"),
        Transaction.transaction_type,
        func.coalesce(func.sum(Transaction.amount), 0)
    ).filter(*base_filter).group_by("m", Transaction.transaction_type).order_by("m").all()

    months_map: dict[str, dict] = {}
    for m_label, typ, amt in trend_rows:
        if m_label not in months_map:
            months_map[m_label] = {"income": Decimal("0.00"), "expense": Decimal("0.00")}
        if typ == TransactionType.income:
            months_map[m_label]["income"] += Decimal(str(amt))
        elif typ == TransactionType.expense:
            months_map[m_label]["expense"] += Decimal(str(amt))

    monthly_trend = [
        MonthlyTrend(
            month=k,
            income=v["income"],
            expense=v["expense"],
            savings=v["income"] - v["expense"]
        ) for k, v in sorted(months_map.items())[-6:]
    ]

    # Combined Balance & Individual Member Balances
    accounts = db.query(Account).filter(Account.household_id == h.id, Account.is_active.is_(True)).all()
    account_outs: list[AccountOut] = []
    combined_balance = Decimal("0.00")

    for acc in accounts:
        bal = compute_account_balance(acc, h.id, db)
        combined_balance += bal
        m_name = acc.member.name if acc.member else "Joint / Family"
        account_outs.append(AccountOut(
            id=acc.id,
            name=acc.name,
            account_type=acc.account_type,
            opening_balance=acc.opening_balance,
            current_balance=bal,
            member_id=acc.member_id,
            member_name=m_name,
            is_active=acc.is_active
        ))

    members = db.query(FamilyMember).filter(FamilyMember.household_id == h.id, FamilyMember.is_active.is_(True)).order_by(FamilyMember.name).all()
    member_balances: list[MemberBalanceOut] = []

    for m in members:
        m_accs = [a for a in account_outs if a.member_id == m.id]
        m_total = sum((a.current_balance for a in m_accs), Decimal("0.00"))
        member_balances.append(MemberBalanceOut(
            member_id=m.id,
            member_name=m.name,
            relationship_label=m.relationship_label,
            role=m.role,
            email=m.email,
            total_balance=m_total,
            account_count=len(m_accs),
            accounts=m_accs
        ))

    joint_accs = [a for a in account_outs if a.member_id is None]
    if joint_accs:
        j_total = sum((a.current_balance for a in joint_accs), Decimal("0.00"))
        member_balances.append(MemberBalanceOut(
            member_id=None,
            member_name="Joint Family Accounts",
            relationship_label="Shared",
            role="member",
            email=None,
            total_balance=j_total,
            account_count=len(joint_accs),
            accounts=joint_accs
        ))

    return DashboardOut(
        combined_balance=combined_balance,
        member_balances=member_balances,
        total_income=income,
        total_expenses=expenses,
        net_savings=income - expenses,
        transaction_count=count,
        category_breakdown=breakdown,
        monthly_trend=monthly_trend
    )


# ==========================================
# BUDGETS
# ==========================================

@router.get("/budgets", response_model=list[BudgetOut])
def list_budgets(h: Household = Depends(current_household), db: Session = Depends(get_db)):
    budgets = db.query(Budget).filter(Budget.household_id == h.id, Budget.is_active.is_(True)).all()
    results = []
    for b in budgets:
        q = db.query(func.coalesce(func.sum(Transaction.amount), 0)).filter(
            Transaction.household_id == h.id,
            Transaction.transaction_type == TransactionType.expense,
            Transaction.deleted_at.is_(None),
            func.date_trunc("month", Transaction.transaction_date) == func.date_trunc("month", func.now())
        )
        if b.category_id:
            q = q.filter(Transaction.category_id == b.category_id)

        spent = Decimal(str(q.scalar() or 0))
        results.append(BudgetOut(
            id=b.id,
            name=b.name,
            category_id=b.category_id,
            category_name=b.category.name if b.category else "All Categories",
            monthly_limit=b.monthly_limit,
            spent_amount=spent,
            month=b.month,
            is_active=b.is_active
        ))
    return results

@router.post("/budgets", response_model=BudgetOut, status_code=201)
def add_budget(payload: BudgetIn, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    b = Budget(household_id=h.id, **payload.model_dump())
    db.add(b)
    db.commit()
    db.refresh(b)
    return BudgetOut(
        id=b.id,
        name=b.name,
        category_id=b.category_id,
        category_name=b.category.name if b.category else "All Categories",
        monthly_limit=b.monthly_limit,
        spent_amount=Decimal("0.00"),
        month=b.month,
        is_active=b.is_active
    )

@router.delete("/budgets/{budget_id}", status_code=204)
def delete_budget(budget_id: str, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    b = db.query(Budget).filter(Budget.id == budget_id, Budget.household_id == h.id).first()
    if not b:
        raise HTTPException(status_code=404, detail="Budget not found")
    b.is_active = False
    db.commit()


# ==========================================
# SAVINGS GOALS
# ==========================================

@router.get("/savings-goals", response_model=list[SavingsGoalOut])
def list_savings_goals(h: Household = Depends(current_household), db: Session = Depends(get_db)):
    return db.query(SavingsGoal).filter(SavingsGoal.household_id == h.id).order_by(SavingsGoal.created_at.desc()).all()

@router.post("/savings-goals", response_model=SavingsGoalOut, status_code=201)
def add_savings_goal(payload: SavingsGoalIn, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    goal = SavingsGoal(household_id=h.id, **payload.model_dump())
    db.add(goal)
    db.commit()
    db.refresh(goal)
    return goal

@router.post("/savings-goals/{goal_id}/contribute", response_model=SavingsGoalOut)
def contribute_to_goal(goal_id: str, payload: SavingsGoalContributeIn, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    goal = db.query(SavingsGoal).filter(SavingsGoal.id == goal_id, SavingsGoal.household_id == h.id).first()
    if not goal:
        raise HTTPException(status_code=404, detail="Savings goal not found")
    goal.current_amount += payload.amount
    if goal.current_amount >= goal.target_amount:
        goal.is_completed = True
    db.commit()
    db.refresh(goal)
    return goal

@router.delete("/savings-goals/{goal_id}", status_code=204)
def delete_savings_goal(goal_id: str, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    goal = db.query(SavingsGoal).filter(SavingsGoal.id == goal_id, SavingsGoal.household_id == h.id).first()
    if not goal:
        raise HTTPException(status_code=404, detail="Savings goal not found")
    db.delete(goal)
    db.commit()


# ==========================================
# LOANS & BORROWING LEDGER (INTEGRATED WITH ACCOUNTS)
# ==========================================

@router.get("/loans", response_model=list[LoanOut])
def list_loans(h: Household = Depends(current_household), db: Session = Depends(get_db)):
    loans = db.query(Loan).filter(Loan.household_id == h.id).order_by(Loan.is_settled, Loan.loan_date.desc()).all()
    results = []
    for ln in loans:
        rem = max(Decimal("0.00"), ln.principal_amount - ln.repaid_amount)
        results.append(LoanOut(
            id=ln.id,
            person_name=ln.person_name,
            loan_type=ln.loan_type,
            principal_amount=ln.principal_amount,
            repaid_amount=ln.repaid_amount,
            remaining_amount=rem,
            account_id=ln.account_id,
            account_name=ln.account.name if ln.account else None,
            member_id=ln.member_id,
            member_name=ln.member.name if ln.member else None,
            loan_date=ln.loan_date or ln.created_at,
            due_date=ln.due_date,
            description=ln.description,
            is_settled=ln.is_settled,
            created_at=ln.created_at
        ))
    return results

@router.post("/loans", response_model=LoanOut, status_code=201)
def add_loan(
    payload: LoanIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    account = db.query(Account).filter(Account.id == payload.account_id, Account.household_id == h.id, Account.is_active.is_(True)).first()
    if not account:
        raise HTTPException(status_code=404, detail="Selected account not found.")

    member = None
    if payload.member_id:
        member = db.query(FamilyMember).filter(FamilyMember.id == payload.member_id, FamilyMember.household_id == h.id).first()
        if not member:
            raise HTTPException(status_code=404, detail="Selected family member not found.")

    # 1. REQUIREMENT: If lending money out, account balance cannot be negative
    if payload.loan_type == "lent":
        current_bal = compute_account_balance(account, h.id, db)
        if current_bal < payload.principal_amount:
            raise HTTPException(
                status_code=422,
                detail=f"Cannot give loan of ₹{payload.principal_amount:,.2f}. Account '{account.name}' only has available balance ₹{current_bal:,.2f}."
            )

    # 2. Create Loan with specified loan_date
    target_date = payload.loan_date or datetime.now(timezone.utc)
    ln = Loan(
        household_id=h.id,
        person_name=payload.person_name,
        loan_type=payload.loan_type,
        principal_amount=payload.principal_amount,
        account_id=payload.account_id,
        member_id=payload.member_id,
        loan_date=target_date,
        due_date=payload.due_date,
        description=payload.description
    )
    db.add(ln)
    db.flush()

    # 3. Create linked transaction to debit or credit the account
    if payload.loan_type == "lent":
        # Debit Prabodh's account
        tx = Transaction(
            household_id=h.id,
            account_id=account.id,
            member_id=payload.member_id or account.member_id,
            loan_id=ln.id,
            transaction_type=TransactionType.expense,
            direction="out",
            amount=payload.principal_amount,
            description=f"Loan given to {payload.person_name} ({payload.description or 'Personal Loan'})",
            transaction_date=target_date
        )
    else:
        # Credit the account with borrowed funds
        tx = Transaction(
            household_id=h.id,
            account_id=account.id,
            member_id=payload.member_id or account.member_id,
            loan_id=ln.id,
            transaction_type=TransactionType.income,
            direction="in",
            amount=payload.principal_amount,
            description=f"Loan received from {payload.person_name} ({payload.description or 'Borrowed'})",
            transaction_date=target_date
        )
    db.add(tx)
    db.add(AuditLog(household_id=h.id, actor_user_id=user.id, entity_type="loan", entity_id=ln.id, action="create"))
    db.commit()
    db.refresh(ln)

    return LoanOut(
        id=ln.id,
        person_name=ln.person_name,
        loan_type=ln.loan_type,
        principal_amount=ln.principal_amount,
        repaid_amount=ln.repaid_amount,
        remaining_amount=ln.principal_amount,
        account_id=ln.account_id,
        account_name=account.name,
        member_id=ln.member_id,
        member_name=member.name if member else None,
        loan_date=ln.loan_date or ln.created_at,
        due_date=ln.due_date,
        description=ln.description,
        is_settled=ln.is_settled,
        created_at=ln.created_at
    )

@router.post("/loans/{loan_id}/repayment", response_model=LoanOut)
def record_loan_repayment(
    loan_id: str,
    payload: LoanRepaymentIn,
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    ln = db.query(Loan).filter(Loan.id == loan_id, Loan.household_id == h.id).first()
    if not ln:
        raise HTTPException(status_code=404, detail="Loan record not found.")

    rem = max(Decimal("0.00"), ln.principal_amount - ln.repaid_amount)
    if payload.amount > rem:
        raise HTTPException(status_code=422, detail=f"Repayment amount (₹{payload.amount:,.2f}) exceeds remaining loan balance (₹{rem:,.2f}).")

    target_acc = db.query(Account).filter(Account.id == payload.account_id, Account.household_id == h.id, Account.is_active.is_(True)).first()
    if not target_acc:
        raise HTTPException(status_code=404, detail="Target account not found.")

    member = None
    if payload.member_id:
        member = db.query(FamilyMember).filter(FamilyMember.id == payload.member_id, FamilyMember.household_id == h.id).first()
        if not member:
            raise HTTPException(status_code=404, detail="Target family member not found.")

    # 1. Update loan repayment
    ln.repaid_amount += payload.amount
    if ln.repaid_amount >= ln.principal_amount:
        ln.is_settled = True

    # 2. REQUIREMENT:
    # "suppose returned then credited to prabodh or family member as per choice"
    repay_date = payload.repayment_date or datetime.now(timezone.utc)
    if ln.loan_type == "lent":
        # Money returned by debtor -> Credit chosen account
        tx = Transaction(
            household_id=h.id,
            account_id=target_acc.id,
            member_id=payload.member_id or target_acc.member_id,
            loan_id=ln.id,
            transaction_type=TransactionType.income,
            direction="in",
            amount=payload.amount,
            description=f"Loan repayment received from {ln.person_name} ({payload.notes or 'Repayment'})",
            transaction_date=repay_date
        )
        db.add(tx)
    else:
        # Repaying borrowed money -> Debit chosen account (must have balance!)
        acc_bal = compute_account_balance(target_acc, h.id, db)
        if acc_bal < payload.amount:
            raise HTTPException(
                status_code=422,
                detail=f"Account balance cannot be negative. Account '{target_acc.name}' has balance ₹{acc_bal:,.2f}, cannot debit ₹{payload.amount:,.2f} for loan repayment."
            )
        tx = Transaction(
            household_id=h.id,
            account_id=target_acc.id,
            member_id=payload.member_id or target_acc.member_id,
            loan_id=ln.id,
            transaction_type=TransactionType.expense,
            direction="out",
            amount=payload.amount,
            description=f"Repayment made for loan from {ln.person_name} ({payload.notes or 'Repayment'})",
            transaction_date=repay_date
        )
        db.add(tx)

    db.add(AuditLog(household_id=h.id, actor_user_id=user.id, entity_type="loan", entity_id=ln.id, action="repayment"))
    db.commit()
    db.refresh(ln)

    new_rem = max(Decimal("0.00"), ln.principal_amount - ln.repaid_amount)
    return LoanOut(
        id=ln.id,
        person_name=ln.person_name,
        loan_type=ln.loan_type,
        principal_amount=ln.principal_amount,
        repaid_amount=ln.repaid_amount,
        remaining_amount=new_rem,
        account_id=ln.account_id,
        account_name=ln.account.name if ln.account else None,
        member_id=payload.member_id or ln.member_id,
        member_name=member.name if member else (ln.member.name if ln.member else None),
        loan_date=ln.loan_date or ln.created_at,
        due_date=ln.due_date,
        description=ln.description,
        is_settled=ln.is_settled,
        created_at=ln.created_at
    )

@router.delete("/loans/{loan_id}", status_code=204)
def delete_loan(loan_id: str, h: Household = Depends(current_household), db: Session = Depends(get_db)):
    ln = db.query(Loan).filter(Loan.id == loan_id, Loan.household_id == h.id).first()
    if not ln:
        raise HTTPException(status_code=404, detail="Loan not found")
    db.delete(ln)
    db.commit()


# ==========================================
# ADMIN HOUSEHOLD & AUDIT MANAGEMENT
# ==========================================

@router.put("/admin/household")
@router.patch("/admin/household")
def update_household(
    payload: HouseholdUpdateIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    if payload.name:
        h.name = payload.name
    if payload.currency:
        h.currency = payload.currency
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="household",
        entity_id=h.id,
        action="update",
        details=f"Admin updated household info: Name={h.name}, Currency={h.currency}"
    ))
    db.commit()
    return {"message": "Household settings updated successfully", "name": h.name, "currency": h.currency}

@router.get("/admin/audit-logs", response_model=list[AuditLogOut])
def get_audit_logs(
    limit: int = Query(default=50, ge=1, le=200),
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    logs = db.query(AuditLog).filter(AuditLog.household_id == h.id).order_by(AuditLog.created_at.desc()).limit(limit).all()
    results = []
    users_cache = {}
    for log in logs:
        if log.actor_user_id not in users_cache:
            u = db.get(User, log.actor_user_id)
            users_cache[log.actor_user_id] = u.full_name if u else "System"
        results.append(AuditLogOut(
            id=log.id,
            actor_user_id=log.actor_user_id,
            actor_name=users_cache[log.actor_user_id],
            entity_type=log.entity_type,
            entity_id=log.entity_id,
            action=log.action,
            details=log.details,
            created_at=log.created_at
        ))
    return results


# ==========================================
# ADMIN DATABASE BACKUP, RESET & RESTORE
# ==========================================

def _iso(dt: datetime | None) -> str | None:
    return dt.isoformat() if dt else None


def _parse_iso(val: str | None) -> datetime | None:
    if not val:
        return None
    return datetime.fromisoformat(val.replace("Z", "+00:00"))


def _build_household_backup(h: Household, actor: User, db: Session) -> dict:
    """Create a complete JSON-serializable snapshot of a household's database records."""
    members = db.query(FamilyMember).filter(FamilyMember.household_id == h.id).all()
    accounts = db.query(Account).filter(Account.household_id == h.id).all()
    categories = db.query(Category).filter(Category.household_id == h.id).all()
    loans = db.query(Loan).filter(Loan.household_id == h.id).all()
    transactions = db.query(Transaction).filter(Transaction.household_id == h.id).all()
    budgets = db.query(Budget).filter(Budget.household_id == h.id).all()
    goals = db.query(SavingsGoal).filter(SavingsGoal.household_id == h.id).all()
    audit_logs = db.query(AuditLog).filter(AuditLog.household_id == h.id).order_by(AuditLog.created_at.desc()).limit(500).all()

    return {
        "backup_version": "1.0",
        "exported_at": _iso(datetime.now(timezone.utc)),
        "exported_by": actor.email,
        "household": {
            "id": h.id,
            "name": h.name,
            "currency": h.currency,
            "created_at": _iso(h.created_at),
        },
        "members": [
            {
                "id": m.id,
                "name": m.name,
                "email": m.email,
                "role": m.role,
                "relationship_label": m.relationship_label,
                "is_active": m.is_active,
                "is_owner_self": m.user_id == h.owner_id,
                "is_actor_self": m.user_id == actor.id,
                "created_at": _iso(m.created_at),
            }
            for m in members
        ],
        "accounts": [
            {
                "id": a.id,
                "member_id": a.member_id,
                "name": a.name,
                "account_type": a.account_type,
                "opening_balance": str(a.opening_balance),
                "is_active": a.is_active,
            }
            for a in accounts
        ],
        "categories": [
            {
                "id": c.id,
                "name": c.name,
                "transaction_type": c.transaction_type.value,
                "is_active": c.is_active,
            }
            for c in categories
        ],
        "loans": [
            {
                "id": ln.id,
                "person_name": ln.person_name,
                "loan_type": ln.loan_type,
                "principal_amount": str(ln.principal_amount),
                "repaid_amount": str(ln.repaid_amount),
                "loan_date": _iso(ln.loan_date or ln.created_at),
                "due_date": _iso(ln.due_date),
                "description": ln.description,
                "member_id": ln.member_id,
                "account_id": ln.account_id,
                "is_settled": ln.is_settled,
                "created_at": _iso(ln.created_at),
            }
            for ln in loans
        ],
        "transactions": [
            {
                "id": t.id,
                "member_id": t.member_id,
                "account_id": t.account_id,
                "category_id": t.category_id,
                "transfer_account_id": t.transfer_account_id,
                "loan_id": t.loan_id,
                "transaction_type": t.transaction_type.value,
                "direction": t.direction,
                "amount": str(t.amount),
                "description": t.description,
                "transaction_date": _iso(t.transaction_date),
                "deleted_at": _iso(t.deleted_at),
                "created_at": _iso(t.created_at),
            }
            for t in transactions
        ],
        "budgets": [
            {
                "id": b.id,
                "category_id": b.category_id,
                "name": b.name,
                "monthly_limit": str(b.monthly_limit),
                "month": b.month,
                "is_active": b.is_active,
                "created_at": _iso(b.created_at),
            }
            for b in budgets
        ],
        "savings_goals": [
            {
                "id": g.id,
                "name": g.name,
                "target_amount": str(g.target_amount),
                "current_amount": str(g.current_amount),
                "target_date": _iso(g.target_date),
                "notes": g.notes,
                "is_completed": g.is_completed,
                "created_at": _iso(g.created_at),
            }
            for g in goals
        ],
        "audit_logs": [
            {
                "id": al.id,
                "entity_type": al.entity_type,
                "entity_id": al.entity_id,
                "action": al.action,
                "details": al.details,
                "created_at": _iso(al.created_at),
            }
            for al in audit_logs
        ],
    }


def _ensure_admin_self_member(h: Household, actor: User, db: Session) -> FamilyMember:
    self_member = db.query(FamilyMember).filter(
        FamilyMember.household_id == h.id,
        FamilyMember.user_id == actor.id,
    ).first()
    if self_member:
        self_member.is_active = True
        self_member.role = "admin"
        return self_member
    self_member = FamilyMember(
        household_id=h.id,
        user_id=actor.id,
        name=actor.full_name,
        email=actor.email.lower().strip(),
        role="admin",
        relationship_label="Self",
        is_active=True,
    )
    db.add(self_member)
    db.flush()
    return self_member


def _wipe_household_data(h: Household, actor: User, reset_scope: str, db: Session) -> dict[str, int]:
    tx_del = db.query(Transaction).filter(Transaction.household_id == h.id).delete(synchronize_session=False)
    loan_del = db.query(Loan).filter(Loan.household_id == h.id).delete(synchronize_session=False)
    budget_del = db.query(Budget).filter(Budget.household_id == h.id).delete(synchronize_session=False)
    goal_del = db.query(SavingsGoal).filter(SavingsGoal.household_id == h.id).delete(synchronize_session=False)

    counts: dict[str, int] = {
        "transactions": int(tx_del or 0),
        "loans": int(loan_del or 0),
        "budgets": int(budget_del or 0),
        "savings_goals": int(goal_del or 0),
        "accounts": 0,
        "categories": 0,
        "members": 0,
    }

    if reset_scope == "transactions_only":
        db.query(Account).filter(Account.household_id == h.id).update(
            {"opening_balance": Decimal("0.00")},
            synchronize_session=False,
        )
        return counts

    # Full household reset: preserve acting admin and household owner accounts so admin stays signed in
    preserved_user_ids = {uid for uid in (actor.id, h.owner_id) if uid}
    counts["accounts"] = int(db.query(Account).filter(Account.household_id == h.id).delete(synchronize_session=False) or 0)
    counts["categories"] = int(db.query(Category).filter(Category.household_id == h.id).delete(synchronize_session=False) or 0)
    db.query(AuditLog).filter(AuditLog.household_id == h.id).delete(synchronize_session=False)

    non_preserved_users = (
        db.query(User)
        .filter(User.household_id == h.id, ~User.id.in_(list(preserved_user_ids)))
        .all()
    )
    non_preserved_ids = [u.id for u in non_preserved_users]
    non_preserved_emails = [u.email.lower().strip() for u in non_preserved_users if u.email]

    if non_preserved_ids or non_preserved_emails:
        otp_filters = []
        if non_preserved_ids:
            otp_filters.append(PasswordResetOTP.user_id.in_(non_preserved_ids))
        if non_preserved_emails:
            otp_filters.append(func.lower(PasswordResetOTP.email).in_(non_preserved_emails))
        db.query(PasswordResetOTP).filter(or_(*otp_filters)).delete(synchronize_session=False)

    counts["members"] = int(
        db.query(FamilyMember)
        .filter(
            FamilyMember.household_id == h.id,
            or_(FamilyMember.user_id.is_(None), ~FamilyMember.user_id.in_(list(preserved_user_ids))),
        )
        .delete(synchronize_session=False)
        or 0
    )

    if non_preserved_ids:
        db.query(User).filter(User.id.in_(non_preserved_ids)).delete(synchronize_session=False)

    db.flush()
    return counts


@router.get("/admin/backup")
def export_household_backup(
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    backup = _build_household_backup(h, user, db)
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="household",
        entity_id=h.id,
        action="export_backup",
        details=f"Admin exported full household database backup ({len(backup['transactions'])} transactions, {len(backup['accounts'])} accounts)."
    ))
    db.commit()

    safe_name = "".join(c.lower() if c.isalnum() else "-" for c in (h.name or "family")).strip("-") or "family"
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    filename = f"ff360-backup-{safe_name}-{stamp}.json"
    return Response(
        content=json.dumps(backup, indent=2),
        media_type="application/json",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@router.post("/admin/reset-database", response_model=AdminResetDatabaseOut)
def reset_household_database(
    payload: AdminResetDatabaseIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    if payload.confirm_text.strip().upper() != "RESET":
        raise HTTPException(status_code=400, detail="Please type RESET exactly to confirm database reset.")
    if not verify_password(payload.admin_password, user.password_hash):
        raise HTTPException(status_code=401, detail="Incorrect administrator password. Database reset aborted.")

    backup_snapshot = _build_household_backup(h, user, db) if payload.create_backup else None
    deleted_counts = _wipe_household_data(h, user, payload.reset_scope, db)

    if payload.reset_scope == "full_household":
        self_member = _ensure_admin_self_member(h, user, db)
        db.add(Account(
            household_id=h.id,
            member_id=self_member.id,
            name="Cash in Hand",
            account_type="cash",
            opening_balance=Decimal("0.00"),
        ))
        db.add(Account(
            household_id=h.id,
            member_id=self_member.id,
            name="Primary Bank Account",
            account_type="bank",
            opening_balance=Decimal("0.00"),
        ))
        for cat_name, tx_type in DEFAULT_CATEGORIES:
            db.add(Category(household_id=h.id, name=cat_name, transaction_type=tx_type))

    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="household",
        entity_id=h.id,
        action="reset_database",
        details=f"Admin performed '{payload.reset_scope}' database reset with automatic backup ({deleted_counts['transactions']} transactions cleared)."
    ))
    db.commit()

    return AdminResetDatabaseOut(
        message=(
            "Full household reset completed with fresh starter accounts after securing your data backup."
            if payload.reset_scope == "full_household"
            else "All transactions, loans, budgets, and goals were cleared and account balances reset to ₹0.00 after securing your backup."
        ),
        reset_scope=payload.reset_scope,
        deleted_counts=deleted_counts,
        backup=backup_snapshot,
    )


@router.post("/admin/restore-backup")
def restore_household_backup(
    payload: AdminRestoreBackupIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db)
):
    data = payload.backup or {}
    if not isinstance(data, dict) or "accounts" not in data or "transactions" not in data:
        raise HTTPException(status_code=400, detail="Invalid backup JSON format. Required keys: 'accounts' and 'transactions'.")

    if payload.replace_existing:
        _wipe_household_data(h, user, "full_household", db)

    self_member = _ensure_admin_self_member(h, user, db)

    # Restore household name/currency if present
    hh_info = data.get("household") or {}
    if isinstance(hh_info, dict):
        if hh_info.get("name"):
            h.name = str(hh_info["name"])[:120]
        if hh_info.get("currency"):
            h.currency = str(hh_info["currency"])[:3]

    # 1. Restore Family Members
    member_map: dict[str, str] = {}
    for m_raw in data.get("members", []):
        old_id = m_raw.get("id")
        if m_raw.get("is_actor_self") or m_raw.get("is_owner_self") or (m_raw.get("email") and m_raw["email"].lower() == user.email.lower()):
            if old_id:
                member_map[old_id] = self_member.id
            continue
        new_m = FamilyMember(
            household_id=h.id,
            name=str(m_raw.get("name") or "Member")[:120],
            email=m_raw.get("email"),
            role=m_raw.get("role") if m_raw.get("role") in ("admin", "member") else "member",
            relationship_label=str(m_raw.get("relationship_label") or "Other")[:60],
            is_active=bool(m_raw.get("is_active", True)),
        )
        db.add(new_m)
        db.flush()
        if old_id:
            member_map[old_id] = new_m.id

    # 2. Restore Accounts
    account_map: dict[str, str] = {}
    for a_raw in data.get("accounts", []):
        old_id = a_raw.get("id")
        new_acc = Account(
            household_id=h.id,
            member_id=member_map.get(a_raw.get("member_id")),
            name=str(a_raw.get("name") or "Account")[:100],
            account_type=str(a_raw.get("account_type") or "bank")[:30],
            opening_balance=Decimal(str(a_raw.get("opening_balance", "0.00"))),
            is_active=bool(a_raw.get("is_active", True)),
        )
        db.add(new_acc)
        db.flush()
        if old_id:
            account_map[old_id] = new_acc.id

    # 3. Restore Categories (deduplicated against defaults)
    ensure_default_categories(h.id, db)
    existing_cats = db.query(Category).filter(Category.household_id == h.id).all()
    cat_lookup = {(c.name.strip().lower(), c.transaction_type.value): c.id for c in existing_cats}
    category_map: dict[str, str] = {}
    for c_raw in data.get("categories", []):
        old_id = c_raw.get("id")
        c_name = str(c_raw.get("name") or "").strip()[:80]
        c_type_str = c_raw.get("transaction_type", "expense")
        if not c_name or c_type_str not in ("income", "expense", "transfer"):
            continue
        key = (c_name.lower(), c_type_str)
        if key in cat_lookup:
            if old_id:
                category_map[old_id] = cat_lookup[key]
        else:
            new_c = Category(
                household_id=h.id,
                name=c_name,
                transaction_type=TransactionType(c_type_str),
                is_active=bool(c_raw.get("is_active", True)),
            )
            db.add(new_c)
            db.flush()
            cat_lookup[key] = new_c.id
            if old_id:
                category_map[old_id] = new_c.id

    # 4. Restore Loans
    loan_map: dict[str, str] = {}
    for l_raw in data.get("loans", []):
        old_id = l_raw.get("id")
        new_l = Loan(
            household_id=h.id,
            person_name=str(l_raw.get("person_name") or "Person")[:120],
            loan_type=l_raw.get("loan_type") if l_raw.get("loan_type") in ("lent", "borrowed") else "lent",
            principal_amount=Decimal(str(l_raw.get("principal_amount", "0.00"))),
            repaid_amount=Decimal(str(l_raw.get("repaid_amount", "0.00"))),
            loan_date=_parse_iso(l_raw.get("loan_date")) or datetime.now(timezone.utc),
            due_date=_parse_iso(l_raw.get("due_date")),
            description=l_raw.get("description"),
            member_id=member_map.get(l_raw.get("member_id")),
            account_id=account_map.get(l_raw.get("account_id")),
            is_settled=bool(l_raw.get("is_settled", False)),
        )
        db.add(new_l)
        db.flush()
        if old_id:
            loan_map[old_id] = new_l.id

    # 5. Restore Transactions
    restored_tx = 0
    for t_raw in data.get("transactions", []):
        mapped_acc = account_map.get(t_raw.get("account_id"))
        if not mapped_acc:
            continue
        tx_type_str = t_raw.get("transaction_type", "expense")
        if tx_type_str not in ("income", "expense", "transfer"):
            continue
        new_tx = Transaction(
            household_id=h.id,
            member_id=member_map.get(t_raw.get("member_id")),
            account_id=mapped_acc,
            category_id=category_map.get(t_raw.get("category_id")),
            transfer_account_id=account_map.get(t_raw.get("transfer_account_id")),
            loan_id=loan_map.get(t_raw.get("loan_id")),
            transaction_type=TransactionType(tx_type_str),
            direction=t_raw.get("direction"),
            amount=Decimal(str(t_raw.get("amount", "0.00"))),
            description=str(t_raw.get("description") or "Restored transaction")[:240],
            transaction_date=_parse_iso(t_raw.get("transaction_date")) or datetime.now(timezone.utc),
            deleted_at=_parse_iso(t_raw.get("deleted_at")),
        )
        db.add(new_tx)
        restored_tx += 1

    # 6. Restore Budgets & Savings Goals
    for b_raw in data.get("budgets", []):
        db.add(Budget(
            household_id=h.id,
            category_id=category_map.get(b_raw.get("category_id")),
            name=str(b_raw.get("name") or "Budget")[:100],
            monthly_limit=Decimal(str(b_raw.get("monthly_limit", "0.00"))),
            month=b_raw.get("month"),
            is_active=bool(b_raw.get("is_active", True)),
        ))

    for g_raw in data.get("savings_goals", []):
        db.add(SavingsGoal(
            household_id=h.id,
            name=str(g_raw.get("name") or "Goal")[:120],
            target_amount=Decimal(str(g_raw.get("target_amount", "0.00"))),
            current_amount=Decimal(str(g_raw.get("current_amount", "0.00"))),
            target_date=_parse_iso(g_raw.get("target_date")),
            notes=g_raw.get("notes"),
            is_completed=bool(g_raw.get("is_completed", False)),
        ))

    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="household",
        entity_id=h.id,
        action="restore_backup",
        details=f"Admin restored household backup ({len(account_map)} accounts, {restored_tx} transactions, {len(loan_map)} loans)."
    ))
    db.commit()

    return {
        "message": f"Backup restored successfully ({len(account_map)} accounts, {restored_tx} transactions, {len(loan_map)} loans).",
        "restored_accounts": len(account_map),
        "restored_transactions": restored_tx,
        "restored_loans": len(loan_map),
    }


def _seed_household_starter(h: Household, admin_user: User, db: Session) -> FamilyMember:
    """Ensure admin self-member, starter Cash & Bank accounts, and default categories exist."""
    self_member = _ensure_admin_self_member(h, admin_user, db)
    db.add(Account(
        household_id=h.id,
        member_id=self_member.id,
        name="Cash in Hand",
        account_type="cash",
        opening_balance=Decimal("0.00"),
    ))
    db.add(Account(
        household_id=h.id,
        member_id=self_member.id,
        name="Primary Bank Account",
        account_type="bank",
        opening_balance=Decimal("0.00"),
    ))
    for cat_name, tx_type in DEFAULT_CATEGORIES:
        db.add(Category(household_id=h.id, name=cat_name, transaction_type=tx_type))
    return self_member


@router.get("/families", response_model=list[FamilySummaryOut])
def list_families(
    user: User = Depends(current_user),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db),
):
    households = _get_accessible_admin_households(user, db) if user.role == "admin" else [h]
    results = []
    for hh in households:
        m_cnt = db.query(FamilyMember).filter(FamilyMember.household_id == hh.id, FamilyMember.is_active.is_(True)).count()
        a_cnt = db.query(Account).filter(Account.household_id == hh.id, Account.is_active.is_(True)).count()
        results.append(FamilySummaryOut(
            id=hh.id,
            name=hh.name,
            currency=hh.currency,
            member_count=m_cnt,
            account_count=a_cnt,
            is_active_workspace=(hh.id == h.id),
        ))
    return results


@router.post("/admin/families", response_model=FamilySummaryOut, status_code=201)
def create_family(
    payload: FamilyCreateIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db),
):
    clean_name = payload.name.strip()
    existing = [hh for hh in _get_accessible_admin_households(user, db) if hh.name.strip().lower() == clean_name.lower()]
    if existing:
        raise HTTPException(status_code=409, detail=f"You already manage a family named '{clean_name}'.")

    new_h = Household(owner_id=user.id, name=clean_name, currency=payload.currency.upper())
    db.add(new_h)
    db.flush()

    _seed_household_starter(new_h, user, db)
    if payload.switch_to:
        user.household_id = new_h.id

    db.add(AuditLog(
        household_id=new_h.id,
        actor_user_id=user.id,
        entity_type="household",
        entity_id=new_h.id,
        action="create",
        details=f"Admin created new family workspace '{new_h.name}'."
    ))
    db.commit()

    return FamilySummaryOut(
        id=new_h.id,
        name=new_h.name,
        currency=new_h.currency,
        member_count=1,
        account_count=2,
        is_active_workspace=(user.household_id == new_h.id),
    )


@router.post("/admin/switch-family")
def switch_family(
    payload: SwitchFamilyIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db),
):
    target_h = _resolve_target_household(payload.household_id, user, h, db)
    user.household_id = target_h.id
    db.commit()
    return {
        "message": f"Switched active family workspace to '{target_h.name}'.",
        "household_id": target_h.id,
        "household_name": target_h.name,
    }


# ==========================================
# MOBILE APP RELEASES & MANDATORY UPDATE CHECK
# ==========================================

_LATEST_RELEASE_CACHE: dict[str, tuple[float, dict | None]] = {}


def invalidate_release_cache(platform: str | None = None):
    if platform:
        _LATEST_RELEASE_CACHE.pop(platform.lower().strip(), None)
    else:
        _LATEST_RELEASE_CACHE.clear()


def _get_latest_release_snapshot(platform: str, db: Session, use_cache: bool = False) -> dict | None:
    plat = platform.lower().strip()
    now = time_mod.time()
    if use_cache and plat in _LATEST_RELEASE_CACHE:
        cached_at, cached_val = _LATEST_RELEASE_CACHE[plat]
        if now - cached_at < 30.0:
            return cached_val

    latest = (
        db.query(AppRelease)
        .filter(AppRelease.platform == plat, AppRelease.is_active.is_(True))
        .order_by(AppRelease.version_code.desc(), AppRelease.created_at.desc())
        .first()
    )
    val = None
    if latest:
        max_min_supported = (
            db.query(func.max(AppRelease.min_supported_version_code))
            .filter(AppRelease.platform == plat, AppRelease.is_active.is_(True))
            .scalar()
        ) or 1
        val = {
            "version_code": latest.version_code,
            "version_name": latest.version_name,
            "min_supported_version_code": max(latest.min_supported_version_code, int(max_min_supported)),
            "is_mandatory": latest.is_mandatory,
            "download_url": latest.download_url,
            "release_notes": latest.release_notes,
            "published_at": latest.created_at,
        }
    _LATEST_RELEASE_CACHE[plat] = (now, val)
    return val


def evaluate_app_version(platform: str, current_version_code: int, db: Session, use_cache: bool = False) -> dict:
    plat = platform.lower().strip()
    snap = _get_latest_release_snapshot(plat, db, use_cache=use_cache)
    if not snap:
        return {
            "platform": plat,
            "current_version_code": current_version_code,
            "latest_version_code": max(1, current_version_code),
            "latest_version_name": "1.0.0",
            "min_supported_version_code": 1,
            "update_available": False,
            "force_update": False,
            "download_url": None,
            "release_notes": None,
            "published_at": None,
        }

    latest_code = snap["version_code"]
    min_code = snap["min_supported_version_code"]
    update_available = latest_code > current_version_code
    force_update = (update_available and snap["is_mandatory"]) or (current_version_code < min_code)
    pub_at = snap["published_at"]
    return {
        "platform": plat,
        "current_version_code": current_version_code,
        "latest_version_code": latest_code,
        "latest_version_name": snap["version_name"],
        "min_supported_version_code": min_code,
        "update_available": update_available,
        "force_update": force_update,
        "download_url": snap["download_url"],
        "release_notes": snap["release_notes"],
        "published_at": pub_at.isoformat() if hasattr(pub_at, "isoformat") else pub_at,
    }


@router.get("/app/version-check", response_model=AppVersionCheckOut)
def check_app_version(
    platform: str = Query(default="android", pattern="^(android|ios)$"),
    current_version_code: int = Query(default=1, ge=0),
    db: Session = Depends(get_db),
):
    return evaluate_app_version(platform, current_version_code, db, use_cache=False)


@router.get("/admin/app-releases", response_model=list[AppReleaseOut])
def list_app_releases(
    platform: str | None = Query(default=None, pattern="^(android|ios)$"),
    user: User = Depends(require_admin),
    db: Session = Depends(get_db),
):
    q = db.query(AppRelease).filter(AppRelease.is_active.is_(True))
    if platform:
        q = q.filter(AppRelease.platform == platform)
    return q.order_by(AppRelease.version_code.desc(), AppRelease.created_at.desc()).all()


@router.post("/admin/app-releases", response_model=AppReleaseOut, status_code=201)
def publish_app_release(
    payload: AppReleaseIn,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db),
):
    dup = (
        db.query(AppRelease)
        .filter(
            AppRelease.platform == payload.platform,
            AppRelease.version_code == payload.version_code,
            AppRelease.is_active.is_(True),
        )
        .first()
    )
    if dup:
        raise HTTPException(
            status_code=409,
            detail=f"An active {payload.platform} release with version_code {payload.version_code} already exists. Use a higher version_code for a new update.",
        )

    effective_min = payload.min_supported_version_code
    if payload.is_mandatory and effective_min < payload.version_code:
        effective_min = payload.version_code

    rel = AppRelease(
        platform=payload.platform,
        version_code=payload.version_code,
        version_name=payload.version_name.strip(),
        min_supported_version_code=effective_min,
        is_mandatory=payload.is_mandatory,
        download_url=payload.download_url.strip(),
        release_notes=payload.release_notes.strip() if payload.release_notes else None,
        published_by_email=user.email,
        is_active=True,
    )
    db.add(rel)
    db.flush()
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="app_release",
        entity_id=rel.id,
        action="publish",
        details=f"Published {rel.platform} app v{rel.version_name} (code {rel.version_code}, mandatory={rel.is_mandatory}).",
    ))
    db.commit()
    db.refresh(rel)
    invalidate_release_cache(payload.platform)
    return rel


@router.delete("/admin/app-releases/{release_id}", status_code=204)
def deactivate_app_release(
    release_id: str,
    user: User = Depends(require_admin),
    h: Household = Depends(current_household),
    db: Session = Depends(get_db),
):
    rel = db.get(AppRelease, release_id)
    if not rel or not rel.is_active:
        raise HTTPException(status_code=404, detail="App release not found")
    rel.is_active = False
    db.add(AuditLog(
        household_id=h.id,
        actor_user_id=user.id,
        entity_type="app_release",
        entity_id=rel.id,
        action="deactivate",
        details=f"Deactivated {rel.platform} release v{rel.version_name} (code {rel.version_code}).",
    ))
    db.commit()
    invalidate_release_cache(rel.platform)
