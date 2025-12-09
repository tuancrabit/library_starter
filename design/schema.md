# Library Management System - Database Schema

## Entity-Relationship Diagram

```mermaid
erDiagram
    auth_users ||--o| user_profiles : "has"
    user_profiles ||--o{ borrowals : "creates"
    user_profiles ||--o{ fines : "receives"
    user_profiles ||--o{ return_confirmations : "confirms"
    
    book_categories ||--o{ books : "categorizes"
    books ||--o{ borrowals : "borrowed_in"
    
    borrowals ||--o| return_requests : "has"
    return_requests ||--o| return_confirmations : "confirmed_by"
    
    fine_types ||--o{ fines : "defines"
    borrowals ||--o{ fines : "generates"
    return_confirmations ||--o{ fines : "creates"
    
    fines ||--o{ fine_payments : "paid_by"

    auth_users {
        uuid id PK
        string email
        timestamp created_at
    }

    user_profiles {
        uuid user_id PK,FK
        string full_name
        string phone
        string address
        enum role
        enum status
        timestamp created_at
        timestamp updated_at
    }

    book_categories {
        uuid id PK
        string name UK
        timestamp created_at
        timestamp updated_at
    }

    books {
        uuid id PK
        string title
        string author
        string isbn
        integer publication_year
        uuid category_id FK
        text description
        integer total_copies
        integer available_copies
        integer borrowed_copies
        enum status
        timestamp created_at
        timestamp updated_at
    }

    borrowals {
        uuid id PK
        uuid user_id FK
        uuid book_id FK
        date borrow_date
        date due_date
        date return_date
        enum status
        text rejection_reason
        integer extension_count
        timestamp created_at
        timestamp updated_at
    }

    return_requests {
        uuid id PK
        uuid borrowal_id FK,UK
        enum status
        timestamp created_at
        timestamp updated_at
    }

    return_confirmations {
        uuid id PK
        uuid return_request_id FK,UK
        uuid borrowal_id FK
        uuid confirmed_by FK
        enum book_condition
        uuid fine_type_id FK
        text notes
        timestamp confirmed_at
        timestamp created_at
    }

    fine_types {
        uuid id PK
        string name UK
        decimal amount
        date effective_date
        timestamp created_at
        timestamp updated_at
    }

    fines {
        uuid id PK
        uuid user_id FK
        uuid borrowal_id FK
        uuid return_confirmation_id FK
        uuid fine_type_id FK
        decimal amount
        enum reason
        text notes
        enum status
        text rejection_reason
        timestamp created_at
        timestamp updated_at
    }

    fine_payments {
        uuid id PK
        uuid fine_id FK
        enum status
        text rejection_reason
        timestamp paid_at
        timestamp confirmed_at
        timestamp created_at
        timestamp updated_at
    }
```

## Table Descriptions

### Core Tables

#### `user_profiles`
Extended user information linked to Supabase Auth users. Stores profile data, role, and account status.

**Key Fields:**
- `user_id`: References `auth.users.id` (UUID)
- `role`: Enum (reader, librarian, admin)
- `status`: Enum (pending, active, disabled)

**Indexes:**
- Primary key on `user_id`
- Index on `role` for role-based queries
- Index on `status` for filtering active users

#### `book_categories`
Categories for organizing books (e.g., Fiction, Science, History).

**Key Fields:**
- `name`: Unique category name

**Indexes:**
- Primary key on `id`
- Unique index on `name`

#### `books`
Book catalog with inventory tracking.

**Key Fields:**
- `total_copies`: Total number of copies
- `available_copies`: Currently available copies
- `borrowed_copies`: Currently borrowed copies
- `status`: Book availability status

**Indexes:**
- Primary key on `id`
- Foreign key index on `category_id`
- Index on `title` for search
- Index on `author` for search
- Index on `isbn` for lookup
- Composite index on `(category_id, status)` for filtering

#### `borrowals`
Borrowing transactions tracking book loans.

**Key Fields:**
- `status`: Enum (pending, approved, rejected, borrowed, returned)
- `extension_count`: Tracks number of extensions (max 1)
- `rejection_reason`: Reason if rejected

**Indexes:**
- Primary key on `id`
- Foreign key indexes on `user_id`, `book_id`
- Index on `status` for filtering
- Index on `due_date` for overdue queries
- Composite index on `(user_id, status)` for user's active loans

#### `return_requests`
Return requests created by readers.

**Key Fields:**
- `borrowal_id`: Unique - one request per borrowal
- `status`: Enum (pending, confirmed)

**Indexes:**
- Primary key on `id`
- Unique foreign key index on `borrowal_id`
- Index on `status` for filtering pending requests

#### `return_confirmations`
Librarian confirmations of book returns with condition assessment.

**Key Fields:**
- `book_condition`: Enum (normal, damaged, lost)
- `fine_type_id`: Applied fine type if applicable
- `confirmed_by`: Librarian who confirmed

**Indexes:**
- Primary key on `id`
- Unique foreign key index on `return_request_id`
- Foreign key indexes on `borrowal_id`, `confirmed_by`, `fine_type_id`

#### `fine_types`
Configurable fine types managed by admins.

**Key Fields:**
- `name`: Unique fine type name
- `amount`: Fine amount
- `effective_date`: When fine type becomes active

**Indexes:**
- Primary key on `id`
- Unique index on `name`

#### `fines`
Individual fine records for violations.

**Key Fields:**
- `reason`: Enum (late_return, damaged, lost)
- `status`: Enum (unpaid, pending_payment, paid, rejected)
- `rejection_reason`: Reason if payment rejected

**Indexes:**
- Primary key on `id`
- Foreign key indexes on `user_id`, `borrowal_id`, `return_confirmation_id`, `fine_type_id`
- Index on `status` for filtering unpaid fines
- Composite index on `(user_id, status)` for user's fines

#### `fine_payments`
Payment records for fines.

**Key Fields:**
- `status`: Enum (pending, confirmed, rejected)
- `rejection_reason`: Reason if rejected

**Indexes:**
- Primary key on `id`
- Foreign key index on `fine_id`
- Index on `status` for filtering pending payments

## Relationship Cardinality

- **auth_users → user_profiles**: One-to-one (each user has one profile)
- **user_profiles → borrowals**: One-to-many (user can have multiple borrowals)
- **books → borrowals**: One-to-many (book can be borrowed multiple times)
- **book_categories → books**: One-to-many (category has many books)
- **borrowals → return_requests**: One-to-one (each borrowal has at most one return request)
- **return_requests → return_confirmations**: One-to-one (each request has one confirmation)
- **borrowals → fines**: One-to-many (borrowal can generate multiple fines)
- **fine_types → fines**: One-to-many (fine type used in many fines)
- **fines → fine_payments**: One-to-many (fine can have multiple payment attempts)

## Critical Indexes for Performance

1. **User queries:**
   - `user_profiles.role` - Role-based access control
   - `user_profiles.status` - Active user filtering

2. **Book search:**
   - `books.title` - Title search
   - `books.author` - Author search
   - `books.isbn` - ISBN lookup
   - `books(category_id, status)` - Category filtering with availability

3. **Borrowal queries:**
   - `borrowals(user_id, status)` - User's active loans
   - `borrowals.due_date` - Overdue detection
   - `borrowals.status` - Status filtering

4. **Return processing:**
   - `return_requests.status` - Pending return requests
   - `return_confirmations(borrowal_id)` - Return history

5. **Fine management:**
   - `fines(user_id, status)` - User's unpaid fines
   - `fine_payments.status` - Pending payment confirmations

