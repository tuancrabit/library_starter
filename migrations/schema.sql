-- ============================================================================
-- Library Management System - Database Schema Migration
-- Database: PostgreSQL (Supabase)
-- ============================================================================
-- This script creates all tables, indexes, RLS policies, and triggers
-- for a production-ready library management system.
-- ============================================================================

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ============================================================================
-- ENUMS
-- ============================================================================

-- User roles
CREATE TYPE user_role AS ENUM ('reader', 'librarian', 'admin');

-- User account status
CREATE TYPE user_status AS ENUM ('pending', 'active', 'disabled');

-- Book status
CREATE TYPE book_status AS ENUM ('available', 'unavailable');

-- Borrowal status
CREATE TYPE borrowal_status AS ENUM ('pending', 'approved', 'rejected', 'borrowed', 'returned');

-- Return request status
CREATE TYPE return_request_status AS ENUM ('pending', 'confirmed');

-- Book condition when returned
CREATE TYPE book_condition AS ENUM ('normal', 'damaged', 'lost');

-- Fine reason
CREATE TYPE fine_reason AS ENUM ('late_return', 'damaged', 'lost');

-- Fine payment status
CREATE TYPE fine_status AS ENUM ('unpaid', 'pending_payment', 'paid', 'rejected');

-- Payment confirmation status
CREATE TYPE payment_status AS ENUM ('pending', 'confirmed', 'rejected');

-- ============================================================================
-- TABLES (in dependency order)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- user_profiles
-- Extended user information linked to Supabase Auth
-- ----------------------------------------------------------------------------
CREATE TABLE user_profiles (
    user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name VARCHAR(50) NOT NULL,
    phone VARCHAR(20),
    address VARCHAR(255),
    role user_role NOT NULL DEFAULT 'reader',
    status user_status NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT full_name_length CHECK (char_length(full_name) > 0 AND char_length(full_name) <= 50),
    CONSTRAINT address_length CHECK (address IS NULL OR char_length(address) <= 255)
);

COMMENT ON TABLE user_profiles IS 'Extended user profiles linked to Supabase Auth users';
COMMENT ON COLUMN user_profiles.user_id IS 'References auth.users.id';
COMMENT ON COLUMN user_profiles.role IS 'User role: reader, librarian, or admin';
COMMENT ON COLUMN user_profiles.status IS 'Account status: pending (awaiting approval), active, or disabled';

-- ----------------------------------------------------------------------------
-- book_categories
-- Categories for organizing books
-- ----------------------------------------------------------------------------
CREATE TABLE book_categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(50) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT name_length CHECK (char_length(name) > 0 AND char_length(name) <= 50)
);

COMMENT ON TABLE book_categories IS 'Book categories for organization';
COMMENT ON COLUMN book_categories.name IS 'Unique category name (e.g., Fiction, Science, History)';

-- ----------------------------------------------------------------------------
-- books
-- Book catalog with inventory tracking
-- ----------------------------------------------------------------------------
CREATE TABLE books (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title VARCHAR(100) NOT NULL,
    author VARCHAR(100) NOT NULL,
    isbn VARCHAR(17),
    publication_year INTEGER,
    category_id UUID NOT NULL REFERENCES book_categories(id) ON DELETE RESTRICT,
    description TEXT NOT NULL,
    total_copies INTEGER NOT NULL DEFAULT 0,
    available_copies INTEGER NOT NULL DEFAULT 0,
    borrowed_copies INTEGER NOT NULL DEFAULT 0,
    status book_status NOT NULL DEFAULT 'available',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT title_length CHECK (char_length(title) > 0 AND char_length(title) <= 100),
    CONSTRAINT author_length CHECK (char_length(author) > 0 AND char_length(author) <= 100),
    CONSTRAINT description_length CHECK (char_length(description) > 0 AND char_length(description) <= 500),
    CONSTRAINT publication_year_range CHECK (publication_year IS NULL OR (publication_year >= 1900 AND publication_year <= EXTRACT(YEAR FROM now()))),
    CONSTRAINT copies_positive CHECK (total_copies >= 0 AND available_copies >= 0 AND borrowed_copies >= 0),
    CONSTRAINT copies_consistency CHECK (total_copies = available_copies + borrowed_copies)
);

COMMENT ON TABLE books IS 'Book catalog with inventory management';
COMMENT ON COLUMN books.total_copies IS 'Total number of copies in inventory';
COMMENT ON COLUMN books.available_copies IS 'Number of copies currently available';
COMMENT ON COLUMN books.borrowed_copies IS 'Number of copies currently borrowed';
COMMENT ON COLUMN books.isbn IS 'ISBN-10 or ISBN-13 format';

-- ----------------------------------------------------------------------------
-- borrowals
-- Borrowing transactions
-- ----------------------------------------------------------------------------
CREATE TABLE borrowals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    book_id UUID NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    borrow_date DATE,
    due_date DATE NOT NULL,
    return_date DATE,
    status borrowal_status NOT NULL DEFAULT 'pending',
    rejection_reason TEXT,
    extension_count INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT rejection_reason_length CHECK (rejection_reason IS NULL OR char_length(rejection_reason) <= 500),
    CONSTRAINT extension_count_limit CHECK (extension_count >= 0 AND extension_count <= 1),
    CONSTRAINT date_consistency CHECK (borrow_date IS NULL OR due_date >= borrow_date),
    CONSTRAINT return_date_consistency CHECK (return_date IS NULL OR (borrow_date IS NOT NULL AND return_date >= borrow_date))
);

COMMENT ON TABLE borrowals IS 'Book borrowing transactions';
COMMENT ON COLUMN borrowals.status IS 'pending: awaiting librarian approval, approved: approved but not yet borrowed, rejected: request rejected, borrowed: currently borrowed, returned: book returned';
COMMENT ON COLUMN borrowals.extension_count IS 'Number of extensions (max 1)';
COMMENT ON COLUMN borrowals.rejection_reason IS 'Reason for rejection if status is rejected';

-- ----------------------------------------------------------------------------
-- return_requests
-- Return requests created by readers
-- ----------------------------------------------------------------------------
CREATE TABLE return_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    borrowal_id UUID NOT NULL UNIQUE REFERENCES borrowals(id) ON DELETE CASCADE,
    status return_request_status NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE return_requests IS 'Return requests created by readers';
COMMENT ON COLUMN return_requests.borrowal_id IS 'Unique - one return request per borrowal';
COMMENT ON COLUMN return_requests.status IS 'pending: awaiting librarian confirmation, confirmed: return confirmed';

-- ----------------------------------------------------------------------------
-- fine_types
-- Configurable fine types managed by admins
-- NOTE: Must be created BEFORE return_confirmations because return_confirmations references it
-- ----------------------------------------------------------------------------
CREATE TABLE fine_types (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(25) NOT NULL UNIQUE,
    amount DECIMAL(10, 2) NOT NULL,
    effective_date DATE NOT NULL DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT name_length CHECK (char_length(name) > 0 AND char_length(name) <= 25),
    CONSTRAINT amount_positive CHECK (amount > 0)
);

COMMENT ON TABLE fine_types IS 'Configurable fine types managed by administrators';
COMMENT ON COLUMN fine_types.name IS 'Unique fine type name (e.g., Minor Damage, Major Damage, Lost Book)';
COMMENT ON COLUMN fine_types.amount IS 'Fine amount in currency units';
COMMENT ON COLUMN fine_types.effective_date IS 'Date when fine type becomes active';

-- ----------------------------------------------------------------------------
-- return_confirmations
-- Librarian confirmations of book returns
-- ----------------------------------------------------------------------------
CREATE TABLE return_confirmations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    return_request_id UUID NOT NULL UNIQUE REFERENCES return_requests(id) ON DELETE CASCADE,
    borrowal_id UUID NOT NULL REFERENCES borrowals(id) ON DELETE CASCADE,
    confirmed_by UUID NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
    book_condition book_condition NOT NULL,
    fine_type_id UUID REFERENCES fine_types(id) ON DELETE SET NULL,
    notes TEXT,
    confirmed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT notes_length CHECK (notes IS NULL OR char_length(notes) <= 500),
    CONSTRAINT fine_required_for_damage CHECK (
        (book_condition = 'normal' AND fine_type_id IS NULL) OR
        (book_condition IN ('damaged', 'lost') AND fine_type_id IS NOT NULL)
    ),
    CONSTRAINT notes_required_for_damage CHECK (
        (book_condition = 'normal') OR
        (book_condition IN ('damaged', 'lost') AND notes IS NOT NULL AND char_length(notes) > 0)
    )
);

COMMENT ON TABLE return_confirmations IS 'Librarian confirmations of book returns with condition assessment';
COMMENT ON COLUMN return_confirmations.book_condition IS 'normal: book in good condition, damaged: book damaged, lost: book lost';
COMMENT ON COLUMN return_confirmations.fine_type_id IS 'Fine type applied if book is damaged or lost';
COMMENT ON COLUMN return_confirmations.notes IS 'Required notes when book is damaged or lost';

-- ----------------------------------------------------------------------------
-- fines
-- Individual fine records
-- ----------------------------------------------------------------------------
CREATE TABLE fines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    borrowal_id UUID REFERENCES borrowals(id) ON DELETE CASCADE,
    return_confirmation_id UUID REFERENCES return_confirmations(id) ON DELETE SET NULL,
    fine_type_id UUID NOT NULL REFERENCES fine_types(id) ON DELETE RESTRICT,
    amount DECIMAL(10, 2) NOT NULL,
    reason fine_reason NOT NULL,
    notes TEXT,
    status fine_status NOT NULL DEFAULT 'unpaid',
    rejection_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT amount_positive CHECK (amount > 0),
    CONSTRAINT notes_length CHECK (notes IS NULL OR char_length(notes) <= 500),
    CONSTRAINT rejection_reason_length CHECK (rejection_reason IS NULL OR char_length(rejection_reason) <= 500)
);

COMMENT ON TABLE fines IS 'Individual fine records for violations';
COMMENT ON COLUMN fines.reason IS 'late_return: returned after due date, damaged: book damaged, lost: book lost';
COMMENT ON COLUMN fines.status IS 'unpaid: fine not paid, pending_payment: payment submitted awaiting confirmation, paid: payment confirmed, rejected: payment rejected';

-- ----------------------------------------------------------------------------
-- fine_payments
-- Payment records for fines
-- ----------------------------------------------------------------------------
CREATE TABLE fine_payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    fine_id UUID NOT NULL REFERENCES fines(id) ON DELETE CASCADE,
    status payment_status NOT NULL DEFAULT 'pending',
    rejection_reason TEXT,
    paid_at TIMESTAMPTZ,
    confirmed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT rejection_reason_length CHECK (rejection_reason IS NULL OR char_length(rejection_reason) <= 500)
);

COMMENT ON TABLE fine_payments IS 'Payment records for fines';
COMMENT ON COLUMN fine_payments.status IS 'pending: payment submitted awaiting confirmation, confirmed: payment confirmed by librarian, rejected: payment rejected';
COMMENT ON COLUMN fine_payments.paid_at IS 'Timestamp when user submitted payment';
COMMENT ON COLUMN fine_payments.confirmed_at IS 'Timestamp when librarian confirmed payment';

-- ============================================================================
-- INDEXES
-- ============================================================================

-- user_profiles indexes
CREATE INDEX idx_user_profiles_role ON user_profiles(role);
CREATE INDEX idx_user_profiles_status ON user_profiles(status);
CREATE INDEX idx_user_profiles_role_status ON user_profiles(role, status);

-- books indexes
CREATE INDEX idx_books_category_id ON books(category_id);
CREATE INDEX idx_books_title ON books(title);
CREATE INDEX idx_books_author ON books(author);
CREATE INDEX idx_books_isbn ON books(isbn) WHERE isbn IS NOT NULL;
CREATE INDEX idx_books_category_status ON books(category_id, status);
CREATE INDEX idx_books_status ON books(status);

-- borrowals indexes
CREATE INDEX idx_borrowals_user_id ON borrowals(user_id);
CREATE INDEX idx_borrowals_book_id ON borrowals(book_id);
CREATE INDEX idx_borrowals_status ON borrowals(status);
CREATE INDEX idx_borrowals_due_date ON borrowals(due_date);
CREATE INDEX idx_borrowals_user_status ON borrowals(user_id, status);
CREATE INDEX idx_borrowals_book_status ON borrowals(book_id, status);

-- return_requests indexes
CREATE INDEX idx_return_requests_borrowal_id ON return_requests(borrowal_id);
CREATE INDEX idx_return_requests_status ON return_requests(status);

-- return_confirmations indexes
CREATE INDEX idx_return_confirmations_borrowal_id ON return_confirmations(borrowal_id);
CREATE INDEX idx_return_confirmations_confirmed_by ON return_confirmations(confirmed_by);
CREATE INDEX idx_return_confirmations_fine_type_id ON return_confirmations(fine_type_id);

-- fine_types indexes
CREATE INDEX idx_fine_types_effective_date ON fine_types(effective_date);

-- fines indexes
CREATE INDEX idx_fines_user_id ON fines(user_id);
CREATE INDEX idx_fines_borrowal_id ON fines(borrowal_id);
CREATE INDEX idx_fines_return_confirmation_id ON fines(return_confirmation_id);
CREATE INDEX idx_fines_fine_type_id ON fines(fine_type_id);
CREATE INDEX idx_fines_status ON fines(status);
CREATE INDEX idx_fines_user_status ON fines(user_id, status);

-- fine_payments indexes
CREATE INDEX idx_fine_payments_fine_id ON fine_payments(fine_id);
CREATE INDEX idx_fine_payments_status ON fine_payments(status);

-- ============================================================================
-- FUNCTIONS
-- ============================================================================

-- Function to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION update_updated_at_column() IS 'Trigger function to automatically update updated_at timestamp';

-- ============================================================================
-- TRIGGERS
-- ============================================================================

-- Auto-update updated_at triggers
CREATE TRIGGER update_user_profiles_updated_at
    BEFORE UPDATE ON user_profiles
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_book_categories_updated_at
    BEFORE UPDATE ON book_categories
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_books_updated_at
    BEFORE UPDATE ON books
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_borrowals_updated_at
    BEFORE UPDATE ON borrowals
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_return_requests_updated_at
    BEFORE UPDATE ON return_requests
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_fine_types_updated_at
    BEFORE UPDATE ON fine_types
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_fines_updated_at
    BEFORE UPDATE ON fines
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_fine_payments_updated_at
    BEFORE UPDATE ON fine_payments
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- ============================================================================
-- ROW LEVEL SECURITY (RLS)
-- ============================================================================

-- Enable RLS on all tables
ALTER TABLE user_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE book_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE books ENABLE ROW LEVEL SECURITY;
ALTER TABLE borrowals ENABLE ROW LEVEL SECURITY;
ALTER TABLE return_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE return_confirmations ENABLE ROW LEVEL SECURITY;
ALTER TABLE fine_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE fines ENABLE ROW LEVEL SECURITY;
ALTER TABLE fine_payments ENABLE ROW LEVEL SECURITY;

-- ============================================================================
-- RLS POLICIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- user_profiles policies
-- ----------------------------------------------------------------------------

-- Users can view their own profile
CREATE POLICY "Users can view own profile"
    ON user_profiles FOR SELECT
    USING (auth.uid() = user_id);

-- Users can update their own profile (limited fields)
CREATE POLICY "Users can update own profile"
    ON user_profiles FOR UPDATE
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- Librarians and admins can view all profiles
CREATE POLICY "Librarians and admins can view all profiles"
    ON user_profiles FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- Admins can update any profile (including role and status)
CREATE POLICY "Admins can update any profile"
    ON user_profiles FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role = 'admin'
        )
    );

-- Users can insert their own profile on registration
CREATE POLICY "Users can insert own profile"
    ON user_profiles FOR INSERT
    WITH CHECK (auth.uid() = user_id);

-- ----------------------------------------------------------------------------
-- book_categories policies
-- ----------------------------------------------------------------------------

-- Everyone can view book categories (public)
CREATE POLICY "Anyone can view book categories"
    ON book_categories FOR SELECT
    USING (true);

-- Only librarians and admins can manage categories
CREATE POLICY "Librarians and admins can manage categories"
    ON book_categories FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- ----------------------------------------------------------------------------
-- books policies
-- ----------------------------------------------------------------------------

-- Everyone can view books (public)
CREATE POLICY "Anyone can view books"
    ON books FOR SELECT
    USING (true);

-- Only librarians and admins can manage books
CREATE POLICY "Librarians and admins can manage books"
    ON books FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- ----------------------------------------------------------------------------
-- borrowals policies
-- ----------------------------------------------------------------------------

-- Users can view their own borrowals
CREATE POLICY "Users can view own borrowals"
    ON borrowals FOR SELECT
    USING (auth.uid() = user_id);

-- Users can create borrowal requests
CREATE POLICY "Users can create borrowal requests"
    ON borrowals FOR INSERT
    WITH CHECK (auth.uid() = user_id);

-- Librarians and admins can view all borrowals
CREATE POLICY "Librarians and admins can view all borrowals"
    ON borrowals FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- Librarians and admins can update borrowals (approve/reject/confirm)
CREATE POLICY "Librarians and admins can update borrowals"
    ON borrowals FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- ----------------------------------------------------------------------------
-- return_requests policies
-- ----------------------------------------------------------------------------

-- Users can view their own return requests
CREATE POLICY "Users can view own return requests"
    ON return_requests FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM borrowals
            WHERE borrowals.id = return_requests.borrowal_id
            AND borrowals.user_id = auth.uid()
        )
    );

-- Users can create return requests for their borrowals
CREATE POLICY "Users can create return requests"
    ON return_requests FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM borrowals
            WHERE borrowals.id = return_requests.borrowal_id
            AND borrowals.user_id = auth.uid()
        )
    );

-- Librarians and admins can view all return requests
CREATE POLICY "Librarians and admins can view all return requests"
    ON return_requests FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- Librarians and admins can update return requests
CREATE POLICY "Librarians and admins can update return requests"
    ON return_requests FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- ----------------------------------------------------------------------------
-- return_confirmations policies
-- ----------------------------------------------------------------------------

-- Users can view return confirmations for their borrowals
CREATE POLICY "Users can view own return confirmations"
    ON return_confirmations FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM borrowals
            WHERE borrowals.id = return_confirmations.borrowal_id
            AND borrowals.user_id = auth.uid()
        )
    );

-- Librarians and admins can view all return confirmations
CREATE POLICY "Librarians and admins can view all return confirmations"
    ON return_confirmations FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- Only librarians and admins can create return confirmations
CREATE POLICY "Librarians and admins can create return confirmations"
    ON return_confirmations FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
        AND confirmed_by = auth.uid()
    );

-- ----------------------------------------------------------------------------
-- fine_types policies
-- ----------------------------------------------------------------------------

-- Everyone can view fine types (public)
CREATE POLICY "Anyone can view fine types"
    ON fine_types FOR SELECT
    USING (true);

-- Only admins can manage fine types
CREATE POLICY "Admins can manage fine types"
    ON fine_types FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role = 'admin'
        )
    );

-- ----------------------------------------------------------------------------
-- fines policies
-- ----------------------------------------------------------------------------

-- Users can view their own fines
CREATE POLICY "Users can view own fines"
    ON fines FOR SELECT
    USING (auth.uid() = user_id);

-- Librarians and admins can view all fines
CREATE POLICY "Librarians and admins can view all fines"
    ON fines FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- System (librarians/admins) can create fines
CREATE POLICY "Librarians and admins can create fines"
    ON fines FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- Librarians and admins can update fines (confirm payments, reject payments)
CREATE POLICY "Librarians and admins can update fines"
    ON fines FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- ----------------------------------------------------------------------------
-- fine_payments policies
-- ----------------------------------------------------------------------------

-- Users can view payments for their own fines
CREATE POLICY "Users can view own fine payments"
    ON fine_payments FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM fines
            WHERE fines.id = fine_payments.fine_id
            AND fines.user_id = auth.uid()
        )
    );

-- Users can create payment records for their fines
CREATE POLICY "Users can create fine payments"
    ON fine_payments FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM fines
            WHERE fines.id = fine_payments.fine_id
            AND fines.user_id = auth.uid()
        )
    );

-- Librarians and admins can view all fine payments
CREATE POLICY "Librarians and admins can view all fine payments"
    ON fine_payments FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- Librarians and admins can update fine payments (confirm/reject)
CREATE POLICY "Librarians and admins can update fine payments"
    ON fine_payments FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM user_profiles
            WHERE user_id = auth.uid()
            AND role IN ('librarian', 'admin')
        )
    );

-- ============================================================================
-- END OF MIGRATION
-- ============================================================================
