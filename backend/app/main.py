"""Insulink backend – FastAPI application.

Run locally:   uvicorn app.main:app --reload        (from the backend/ folder)
Without Supabase settings the API starts with the in-memory store (data is lost on restart).
"""
from __future__ import annotations

from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .deps import get_settings
from .routers import account, ai, directory, foods, notifications, patient, physician

app = FastAPI(title="Insulink API", version="0.1.0",
              description="Cross-platform T1D monitoring and clinical decision-support system (SRS v1.8)")

app.add_middleware(CORSMiddleware, allow_origins=get_settings().cors_origins, allow_methods=["*"], allow_headers=["*"])


@app.exception_handler(HTTPException)
async def http_error(_: Request, exc: HTTPException) -> JSONResponse:
    detail = exc.detail if isinstance(exc.detail, dict) else {"code": "error", "message": str(exc.detail)}
    return JSONResponse(status_code=exc.status_code, content={"error": detail})


@app.exception_handler(RequestValidationError)
async def validation_error(_: Request, exc: RequestValidationError) -> JSONResponse:
    first = exc.errors()[0] if exc.errors() else {}
    return JSONResponse(status_code=400, content={"error": {"code": "invalid_request", "message": first.get("msg", "Invalid request"),
                                                            "field": ".".join(str(p) for p in first.get("loc", []))}})


@app.get("/health", tags=["system"])
def health() -> dict:
    """Also used by the daily keep-alive job (NFR-04)."""
    return {"status": "ok", "store": "memory" if get_settings().use_memory_repo else "supabase"}


app.include_router(account.router)
app.include_router(patient.router)
app.include_router(ai.router)
app.include_router(physician.router)
app.include_router(notifications.router)
app.include_router(foods.router)
app.include_router(directory.router)
