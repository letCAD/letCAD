// Making shapes: building blocks, wires, faces, sweeps and lofts.
#include "Bridge.hpp"

#include <BRepAdaptor_CompCurve.hxx>
#include <BRepAdaptor_Curve.hxx>
#include <BRepBuilderAPI_MakeEdge.hxx>
#include <BRepBuilderAPI_MakeFace.hxx>
#include <BRepBuilderAPI_MakePolygon.hxx>
#include <BRepBuilderAPI_MakeSolid.hxx>
#include <BRepBuilderAPI_MakeVertex.hxx>
#include <BRepBuilderAPI_MakeWire.hxx>
#include <BRepClass3d_SolidClassifier.hxx>
#include <BRepOffsetAPI_MakePipeShell.hxx>
#include <BRepOffsetAPI_ThruSections.hxx>
#include <BRepPrimAPI_MakeBox.hxx>
#include <BRepPrimAPI_MakeCone.hxx>
#include <BRepPrimAPI_MakeCylinder.hxx>
#include <BRepPrimAPI_MakePrism.hxx>
#include <BRepPrimAPI_MakeRevol.hxx>
#include <BRepPrimAPI_MakeSphere.hxx>
#include <BRepTools_WireExplorer.hxx>
#include <BRepTopAdaptor_FClass2d.hxx>
#include <BRep_Builder.hxx>
#include <BRep_Tool.hxx>
#include <GC_MakeArcOfCircle.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <GCPnts_TangentialDeflection.hxx>
#include <GeomAPI_Interpolate.hxx>
#include <Geom_BSplineCurve.hxx>
#include <Geom_Surface.hxx>
#include <Geom_TrimmedCurve.hxx>
#include <NCollection_Array1.hxx>
#include <NCollection_HArray1.hxx>
#include <NCollection_List.hxx>
#include <Precision.hxx>
#include <TopoDS_Compound.hxx>
#include <TopoDS_Shell.hxx>
#include <TopoDS_Solid.hxx>
#include <gp_Ax1.hxx>
#include <gp_Ax2.hxx>
#include <gp_Circ.hxx>
#include <gp_Dir.hxx>

#include <vector>

void kbRelease(KBShape *shape) { delete shape; }
void kbFree(void *memory) { std::free(memory); }

// MARK: - Building blocks

KBMade kbBox(KBVector corner, double x, double y, double z) {
    return made([&] { return BRepPrimAPI_MakeBox(point(corner), x, y, z).Shape(); });
}

KBMade kbCylinder(KBVector base, KBVector axis, double radius, double height) {
    return made([&] { return BRepPrimAPI_MakeCylinder(gp_Ax2(point(base), direction(axis)), radius, height).Shape(); });
}

KBMade kbCone(KBVector base, KBVector axis, double bottomRadius, double topRadius, double height) {
    return made([&] {
        return BRepPrimAPI_MakeCone(gp_Ax2(point(base), direction(axis)), bottomRadius, topRadius, height).Shape();
    });
}

KBMade kbSphere(KBVector centre, double radius) {
    return made([&] { return BRepPrimAPI_MakeSphere(point(centre), radius).Shape(); });
}

KBMade kbVertex(KBVector at) {
    return made([&] { return BRepBuilderAPI_MakeVertex(point(at)).Shape(); });
}

KBMade kbCompound(const KBIn *shapes, int32_t count) {
    return made([&] {
        TopoDS_Compound all;
        if (count <= 0) return TopoDS_Shape();
        BRep_Builder builder;
        builder.MakeCompound(all);
        for (int32_t i = 0; i < count; i++) builder.Add(all, shapes[i]->shape);
        return TopoDS_Shape(all);
    });
}

KBMade kbSolidFromShells(const KBIn *shapes, int32_t count) {
    return made([&] {
        BRepBuilderAPI_MakeSolid solid;
        for (int32_t i = 0; i < count; i++) {
            const ShapeMap shells = parts(shapes[i]->shape, TopAbs_SHELL);
            if (shells.IsEmpty()) {
                if (i == 0) return TopoDS_Shape();
                continue;
            }
            TopoDS_Shell shell = TopoDS::Shell(shells(1));
            if (i > 0 && BRep_Tool::IsClosed(shell)) {
                // a hollow faces the other way: endlessly far away counts as inside it
                BRepClass3d_SolidClassifier alone(BRepBuilderAPI_MakeSolid(shell).Solid());
                alone.PerformInfinitePoint(Precision::Confusion());
                if (alone.State() == TopAbs_OUT) shell.Reverse();
            }
            solid.Add(shell);
        }
        return count > 0 && solid.IsDone() ? TopoDS_Shape(solid.Solid()) : TopoDS_Shape();
    });
}

// MARK: - Faces

KBMade kbFace(KBIn wire, bool planar) {
    return made([&] {
        BRepBuilderAPI_MakeFace face(TopoDS::Wire(wire->shape), planar);
        return face.IsDone() ? TopoDS_Shape(face.Face()) : TopoDS_Shape();
    });
}

KBMade kbFaceWithHoles(KBIn outer, const KBIn *holes, int32_t count) {
    return made([&] {
        BRepBuilderAPI_MakeFace face(TopoDS::Wire(outer->shape), true);
        if (!face.IsDone()) return TopoDS_Shape();
        const occ::handle<Geom_Surface> plane = BRep_Tool::Surface(face.Face());
        for (int32_t i = 0; i < count; i++) {
            TopoDS_Wire hole = TopoDS::Wire(holes[i]->shape);
            // drawn alone on the same plane, a hole's wire goes round the outside of it, not the inside
            BRepBuilderAPI_MakeFace alone(plane, hole, false);
            if (!alone.IsDone()) return TopoDS_Shape();
            BRepTopAdaptor_FClass2d side(alone.Face(), Precision::PConfusion());
            if (side.PerformInfinitePoint() == TopAbs_OUT) hole.Reverse();
            face.Add(hole);
            if (!face.IsDone()) return TopoDS_Shape();
        }
        return TopoDS_Shape(face.Face());
    });
}

// MARK: - Sweeps and lofts

KBMade kbExtrude(KBIn shape, KBVector by) {
    return made([&] {
        // these make a shape whose check never ends
        const double square = by.x * by.x + by.y * by.y + by.z * by.z;
        if (!isFinite(by) || !isFinite(square) || square <= 0) return TopoDS_Shape();
        return BRepPrimAPI_MakePrism(shape->shape, vector(by)).Shape();
    });
}

KBMade kbRevolve(KBIn shape, KBVector origin, KBVector axis, double angle, bool whole) {
    return made([&] {
        if (!isFinite(origin) || !isFinite(axis) || !isFinite(angle) || std::abs(angle) > 1e4) return TopoDS_Shape();
        const gp_Ax1 around(point(origin), direction(axis));
        return whole ? BRepPrimAPI_MakeRevol(shape->shape, around).Shape()
                     : BRepPrimAPI_MakeRevol(shape->shape, around, angle).Shape();
    });
}

KBMade kbSweep(KBIn spine, KBIn profile, KBSweepMode mode, KBVector binormal, const KBShape *guide,
               int32_t transition, bool contact, bool correction, bool solid) {
    return made([&] {
        BRepOffsetAPI_MakePipeShell pipe(TopoDS::Wire(spine->shape));
        switch (mode) {
        case KBSweepFrenet: pipe.SetMode(true); break;
        case KBSweepCorrectedFrenet: pipe.SetMode(false); break;
        case KBSweepFixed: pipe.SetMode(direction(binormal)); break;
        case KBSweepAuxiliary:
            if (!guide) return TopoDS_Shape();
            pipe.SetMode(TopoDS::Wire(guide->shape), false);
            break;
        }
        pipe.SetTransitionMode(transition == 1   ? BRepBuilderAPI_RightCorner
                               : transition == 2 ? BRepBuilderAPI_RoundCorner
                                                 : BRepBuilderAPI_Transformed);
        pipe.Add(profile->shape, contact, correction);
        if (!pipe.IsReady()) return TopoDS_Shape();
        pipe.Build();
        if (!pipe.IsDone() || (solid && !pipe.MakeSolid())) return TopoDS_Shape();
        return pipe.Shape();
    });
}

KBMade kbLoft(const KBIn *wires, int32_t count, bool solid, bool ruled, double precision, bool compatible) {
    return made([&] {
        if (count < 2) return TopoDS_Shape();
        BRepOffsetAPI_ThruSections loft(solid, ruled, precision);
        for (int32_t i = 0; i < count; i++) loft.AddWire(TopoDS::Wire(wires[i]->shape));
        loft.CheckCompatibility(compatible);
        loft.Build();
        return loft.IsDone() ? loft.Shape() : TopoDS_Shape();
    });
}

// MARK: - Wires

static TopoDS_Shape wire(const TopoDS_Edge &edge) { return BRepBuilderAPI_MakeWire(edge).Wire(); }

KBMade kbCircle(KBVector centre, KBVector normal, double radius) {
    return made([&] {
        if (!(radius > 0)) return TopoDS_Shape();
        return wire(BRepBuilderAPI_MakeEdge(gp_Circ(gp_Ax2(point(centre), direction(normal)), radius)).Edge());
    });
}

KBMade kbLine(KBVector from, KBVector to) {
    return made([&] { return wire(BRepBuilderAPI_MakeEdge(point(from), point(to)).Edge()); });
}

KBMade kbArc(KBVector start, KBVector middle, KBVector end) {
    return made([&] {
        const GC_MakeArcOfCircle arc(point(start), point(middle), point(end));
        return arc.IsDone() ? wire(BRepBuilderAPI_MakeEdge(arc.Value()).Edge()) : TopoDS_Shape();
    });
}

KBMade kbPolygon(const KBVector *points, int32_t count, bool closed) {
    return made([&] {
        if (count < 2) return TopoDS_Shape();
        BRepBuilderAPI_MakePolygon polygon;
        for (int32_t i = 0; i < count; i++) polygon.Add(point(points[i]));
        if (closed) polygon.Close();
        return polygon.IsDone() ? TopoDS_Shape(polygon.Wire()) : TopoDS_Shape();
    });
}

KBMade kbCubicSpline(const KBVector *poles, int32_t count) {
    return made([&] {
        if (count < 4) return TopoDS_Shape();
        NCollection_Array1<gp_Pnt> points(1, count);
        for (int32_t i = 0; i < count; i++) points(i + 1) = point(poles[i]);
        // evenly spaced, held at both ends
        const int32_t knots = count - 2;
        NCollection_Array1<double> at(1, knots);
        NCollection_Array1<int> times(1, knots);
        for (int32_t i = 1; i <= knots; i++) {
            at(i) = double(i - 1) / (knots - 1);
            times(i) = i == 1 || i == knots ? 4 : 1;
        }
        const occ::handle<Geom_BSplineCurve> curve = new Geom_BSplineCurve(points, at, times, 3);
        return wire(BRepBuilderAPI_MakeEdge(curve).Edge());
    });
}

KBMade kbInterpolate(const KBVector *points, int32_t count, bool closed, double tolerance) {
    return made([&] {
        if (count < 2) return TopoDS_Shape();
        occ::handle<NCollection_HArray1<gp_Pnt>> through = new NCollection_HArray1<gp_Pnt>(1, count);
        for (int32_t i = 0; i < count; i++) through->SetValue(i + 1, point(points[i]));
        GeomAPI_Interpolate curve(through, closed, tolerance);
        curve.Perform();
        return curve.IsDone() ? wire(BRepBuilderAPI_MakeEdge(curve.Curve()).Edge()) : TopoDS_Shape();
    });
}

KBMade kbJoinWires(const KBIn *wires, int32_t count) {
    return made([&] {
        // all at once, as they may be in any order
        NCollection_List<TopoDS_Shape> edges;
        for (int32_t i = 0; i < count; i++) {
            for (BRepTools_WireExplorer edge(TopoDS::Wire(wires[i]->shape)); edge.More(); edge.Next()) edges.Append(edge.Current());
        }
        BRepBuilderAPI_MakeWire all;
        all.Add(edges);
        return all.IsDone() ? TopoDS_Shape(all.Wire()) : TopoDS_Shape();
    });
}

KBMade kbFirstWire(KBIn shape) {
    return made([&] { return part(parts(shape->shape, TopAbs_WIRE), 0); });
}

int32_t kbWireEdgeCount(KBIn wire) {
    return answer(int32_t(0), [&] {
        int32_t count = 0;
        for (BRepTools_WireExplorer edge(TopoDS::Wire(wire->shape)); edge.More(); edge.Next()) count++;
        return count;
    });
}

KBNumbers kbWireEdgePoints(KBIn wire, int32_t index) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        BRepTools_WireExplorer edges(TopoDS::Wire(wire->shape));
        for (int32_t i = 0; i < index && edges.More(); i++) edges.Next();
        if (index < 0 || !edges.More()) return KBNumbers{nullptr, 0};
        const BRepAdaptor_Curve curve(edges.Current());
        // close together, as letCAD leaves out those it doesn't need
        const GCPnts_TangentialDeflection points(curve, 0.01, 0.1);
        const int32_t count = points.NbPoints();
        auto *values = allocate<KBVector>(count);
        for (int32_t i = 0; i < count; i++) values[i] = out(points.Value(i + 1).XYZ());
        return KBNumbers{&values->x, count};
    });
}

bool kbWireLength(KBIn wire, double *result) {
    return answer(false, [&] {
        *result = GCPnts_AbscissaPoint::Length(BRepAdaptor_CompCurve(TopoDS::Wire(wire->shape)));
        return true;
    });
}

bool kbWireTangent(KBIn wire, double at, KBVector *result) {
    return answer(false, [&] {
        const BRepAdaptor_CompCurve curve(TopoDS::Wire(wire->shape));
        const double first = curve.FirstParameter(), last = curve.LastParameter();
        gp_Pnt here;
        gp_Vec along;
        curve.D1(first + at * (last - first), here, along);
        if (along.Magnitude() < gp::Resolution()) return false;
        *result = out(along.Normalized().XYZ());
        return true;
    });
}
